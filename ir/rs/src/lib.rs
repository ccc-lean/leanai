use cranelift::prelude::*;
use cranelift_codegen::ir::{BlockArg, MemFlagsData, UserFuncName};
use cranelift_jit::{JITBuilder, JITModule};
use cranelift_module::{Linkage, Module};
use std::sync::Mutex;

static MODULE: Mutex<Option<JITModule>> = Mutex::new(None);
static BIN_FPS: Mutex<[u64; 4]> = Mutex::new([0; 4]);
static UN_FPS: Mutex<[u64; 5]> = Mutex::new([0; 5]);
static LAST_ERROR: Mutex<String> = Mutex::new(String::new());

fn set_err(msg: &str) { *LAST_ERROR.lock().unwrap() = msg.into(); }

fn with_module<T>(f: impl FnOnce(&mut JITModule) -> Result<T, String>) -> Result<T, String> {
    let mut m = MODULE.lock().unwrap();
    if m.is_none() {
        let mut fb = settings::builder();
        fb.set("use_colocated_libcalls", "false").map_err(|e| format!("{e}"))?;
        fb.set("is_pic", "false").map_err(|e| format!("{e}"))?;
        let isa = cranelift_native::builder()
            .map_err(|e| format!("native: {e}"))?
            .finish(settings::Flags::new(fb))
            .map_err(|e| format!("isa: {e}"))?;
        *m = Some(JITModule::new(JITBuilder::with_isa(isa, cranelift_module::default_libcall_names())));
    }
    f(m.as_mut().unwrap())
}

fn build_bin_kernel(module: &mut JITModule, op_idx: u32) -> Result<u64, String> {
    let i64t = types::I64;
    let f32t = types::F32;
    let mut ctx = module.make_context();
    let sig = Signature {
        params: vec![AbiParam::new(i64t); 4],
        returns: vec![],
        call_conv: module.target_config().default_call_conv,
    };
    let func_name = format!("ir_bin_{op_idx}");
    let fid = module.declare_function(&func_name, Linkage::Local, &sig)
        .map_err(|e| format!("declare: {e}"))?;
    ctx.func.signature = sig;
    ctx.func.name = UserFuncName::user(0, fid.as_u32());
    let mut fctx = FunctionBuilderContext::new();
    let mut bcx = FunctionBuilder::new(&mut ctx.func, &mut fctx);
    let entry = bcx.create_block();
    bcx.switch_to_block(entry);
    bcx.append_block_params_for_function_params(entry);
    let ps = bcx.block_params(entry);
    let (count, a, b, out) = (ps[0], ps[1], ps[2], ps[3]);
    let zero = bcx.ins().iconst(i64t, 0);
    let four = bcx.ins().iconst(i64t, 4);
    let one = bcx.ins().iconst(i64t, 1);
    let hdr = bcx.create_block();
    bcx.ins().jump(hdr, &[BlockArg::Value(zero)]);
    bcx.switch_to_block(hdr);
    bcx.append_block_param(hdr, i64t);
    let i = bcx.block_params(hdr)[0];
    let cond = bcx.ins().icmp(IntCC::UnsignedLessThan, i, count);
    let body = bcx.create_block();
    let exit = bcx.create_block();
    bcx.ins().brif(cond, body, &[], exit, &[]);
    bcx.switch_to_block(body);
    let off = bcx.ins().imul(i, four);
    let pa = bcx.ins().iadd(a, off);
    let pb = bcx.ins().iadd(b, off);
    let po = bcx.ins().iadd(out, off);
    let mf = MemFlagsData::trusted();
    let x = bcx.ins().load(f32t, mf, pa, 0);
    let y = bcx.ins().load(f32t, mf, pb, 0);
    let v = match op_idx {
        0 => bcx.ins().fadd(x, y),
        1 => bcx.ins().fsub(x, y),
        2 => bcx.ins().fmul(x, y),
        _ => bcx.ins().fdiv(x, y),
    };
    bcx.ins().store(mf, v, po, 0);
    let i1 = bcx.ins().iadd(i, one);
    bcx.ins().jump(hdr, &[BlockArg::Value(i1)]);
    bcx.switch_to_block(exit);
    bcx.ins().return_(&[]);
    bcx.seal_all_blocks();
    bcx.finalize(module.target_config());
    module.define_function(fid, &mut ctx).map_err(|e| format!("define: {e}"))?;
    module.clear_context(&mut ctx);
    module.finalize_definitions().map_err(|e| format!("finalize: {e}"))?;
    let fp = module.get_finalized_function(fid);
    Ok(unsafe { std::mem::transmute::<*const u8, u64>(fp) })
}

fn build_un_kernel(module: &mut JITModule, op_idx: u32) -> Result<u64, String> {
    let i64t = types::I64;
    let f32t = types::F32;
    let f64t = types::F64;
    let mut ctx = module.make_context();
    let sig = Signature {
        params: vec![AbiParam::new(i64t); 3],
        returns: vec![],
        call_conv: module.target_config().default_call_conv,
    };
    let func_name = format!("ir_un_{op_idx}");
    let fid = module.declare_function(&func_name, Linkage::Local, &sig)
        .map_err(|e| format!("declare: {e}"))?;
    let exp_sig = Signature {
        params: vec![AbiParam::new(f64t)],
        returns: vec![AbiParam::new(f64t)],
        call_conv: module.target_config().default_call_conv,
    };
    let exp_fid = module.declare_function("exp", Linkage::Import, &exp_sig)
        .map_err(|e| format!("declare exp: {e}"))?;
    let tanh_fid = module.declare_function("tanh", Linkage::Import, &exp_sig)
        .map_err(|e| format!("declare tanh: {e}"))?;
    ctx.func.signature = sig;
    ctx.func.name = UserFuncName::user(0, fid.as_u32());
    let exp_ref = module.declare_func_in_func(exp_fid, &mut ctx.func);
    let tanh_ref = module.declare_func_in_func(tanh_fid, &mut ctx.func);
    let mut fctx = FunctionBuilderContext::new();
    let mut bcx = FunctionBuilder::new(&mut ctx.func, &mut fctx);
    let entry = bcx.create_block();
    bcx.switch_to_block(entry);
    bcx.append_block_params_for_function_params(entry);
    let ps = bcx.block_params(entry);
    let (count, a, out) = (ps[0], ps[1], ps[2]);
    let zero = bcx.ins().iconst(i64t, 0);
    let four = bcx.ins().iconst(i64t, 4);
    let one = bcx.ins().iconst(i64t, 1);
    let hdr = bcx.create_block();
    bcx.ins().jump(hdr, &[BlockArg::Value(zero)]);
    bcx.switch_to_block(hdr);
    bcx.append_block_param(hdr, i64t);
    let i = bcx.block_params(hdr)[0];
    let cond = bcx.ins().icmp(IntCC::UnsignedLessThan, i, count);
    let body = bcx.create_block();
    let exit = bcx.create_block();
    bcx.ins().brif(cond, body, &[], exit, &[]);
    bcx.switch_to_block(body);
    let off = bcx.ins().imul(i, four);
    let pa = bcx.ins().iadd(a, off);
    let po = bcx.ins().iadd(out, off);
    let mf = MemFlagsData::trusted();
    let x = bcx.ins().load(f32t, mf, pa, 0);
    let v = match op_idx {
        0 => {
            let z = bcx.ins().f32const(0.0);
            let c = bcx.ins().fcmp(FloatCC::GreaterThan, x, z);
            bcx.ins().select(c, x, z)
        }
        1 => {
            let xf = bcx.ins().fpromote(f64t, x);
            let neg = bcx.ins().fneg(xf);
            let call = bcx.ins().call(exp_ref, &[neg]);
            let e = bcx.inst_results(call)[0];
            let one_d = bcx.ins().f64const(1.0);
            let d = bcx.ins().fadd(e, one_d);
            let one_d2 = bcx.ins().f64const(1.0);
            let inv = bcx.ins().fdiv(one_d2, d);
            bcx.ins().fdemote(f32t, inv)
        }
        2 => {
            let xf = bcx.ins().fpromote(f64t, x);
            let call = bcx.ins().call(tanh_ref, &[xf]);
            let t = bcx.inst_results(call)[0];
            bcx.ins().fdemote(f32t, t)
        }
        3 => {
            let xf = bcx.ins().fpromote(f64t, x);
            let call = bcx.ins().call(exp_ref, &[xf]);
            let e = bcx.inst_results(call)[0];
            bcx.ins().fdemote(f32t, e)
        }
        _ => bcx.ins().fneg(x),
    };
    bcx.ins().store(mf, v, po, 0);
    let i1 = bcx.ins().iadd(i, one);
    bcx.ins().jump(hdr, &[BlockArg::Value(i1)]);
    bcx.switch_to_block(exit);
    bcx.ins().return_(&[]);
    bcx.seal_all_blocks();
    bcx.finalize(module.target_config());
    module.define_function(fid, &mut ctx).map_err(|e| format!("define: {e}"))?;
    module.clear_context(&mut ctx);
    module.finalize_definitions().map_err(|e| format!("finalize: {e}"))?;
    let fp = module.get_finalized_function(fid);
    Ok(unsafe { std::mem::transmute::<*const u8, u64>(fp) })
}

/// 執行二元 kernel（在 Rust 內部呼叫 JIT'd 函數，結果寫入 out buffer）
#[unsafe(no_mangle)]
pub extern "C" fn leanai_ir_run_bin_rs(op: u32, count: u64,
    a: *const u8, b: *const u8, out: *mut u8) -> i32 {
    if op >= 4 { set_err("bad op"); return -1; }
    // 快取查找
    let cached = BIN_FPS.lock().unwrap()[op as usize];
    let fp = if cached != 0 { cached } else {
        match with_module(|m| build_bin_kernel(m, op)) {
            Ok(fp) => { BIN_FPS.lock().unwrap()[op as usize] = fp; fp }
            Err(e) => { set_err(&e); return -1; }
        }
    };
    type F = unsafe extern "C" fn(u64, *const u8, *const u8, *mut u8);
    unsafe { std::mem::transmute::<u64, F>(fp)(count, a, b, out) };
    0
}

/// 執行一元 kernel
#[unsafe(no_mangle)]
pub extern "C" fn leanai_ir_run_un_rs(op: u32, count: u64,
    a: *const u8, out: *mut u8) -> i32 {
    if op >= 5 { set_err("bad op"); return -1; }
    let cached = UN_FPS.lock().unwrap()[op as usize];
    let fp = if cached != 0 { cached } else {
        match with_module(|m| build_un_kernel(m, op)) {
            Ok(fp) => { UN_FPS.lock().unwrap()[op as usize] = fp; fp }
            Err(e) => { set_err(&e); return -1; }
        }
    };
    type F = unsafe extern "C" fn(u64, *const u8, *mut u8);
    unsafe { std::mem::transmute::<u64, F>(fp)(count, a, out) };
    0
}

#[unsafe(no_mangle)]
pub extern "C" fn leanai_ir_last_error_rs(out: *mut u8, cap: usize) -> i32 {
    let e = LAST_ERROR.lock().unwrap().clone();
    let b = e.as_bytes();
    let n = b.len().min(cap.saturating_sub(1));
    unsafe {
        std::ptr::copy_nonoverlapping(b.as_ptr(), out, n);
        *out.add(n) = 0;
    }
    0
}
