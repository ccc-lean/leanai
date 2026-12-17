/* leanai Packet C shim：libpcap 即時擷取 / 送出。
 *
 * 設計原則（比照 util/ffmpeg 的 shim）：
 * - pcap_t 等 libpcap 物件生命週期全部關在本檔內，
 *   Lean 端只看到 UInt64 handle（即 pcap_t*，0 代表失敗/已關閉）、
 *   String 與 ByteArray，絕不曝露 libpcap 指標型別。
 * - 所有函數對應 Lean 端 `IO α`，故 C 簽名一律回傳 lean_obj_res，
 *   以 lean_io_result_mk_ok 包裝；α 的裝箱方式：
 *   String → lean_mk_string、ByteArray → lean_alloc_sarray、
 *   UInt64 → lean_box_uint64、Bool/Unit → lean_box、
 *   Int32 → lean_box_uint32（相同位元模式）。
 * - String / ByteArray 參數在 Lean 端標 @&（borrowed），
 *   本檔只讀取、不釋放、不保存指標。
 * - 錯誤訊息存入 static last_error 緩衝，Lean 端以
 *   leanai_packet_last_error 取回（比照 util/db 的 last_error 模式）。
 *
 * 需要 libpcap：macOS 內建；Ubuntu/Debian: sudo apt install libpcap-dev。
 * 連結時需 -lpcap。擷取/送出通常需要權限：
 * macOS 開 /dev/bpf* 需 root（或 admin 群組 + ChmodBPF），
 * Linux 需 root 或 CAP_NET_RAW。
 */
#include <lean/lean.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include <pcap/pcap.h>

/* 上一次錯誤訊息（單執行緒使用；擷取迴圈本來就是單執行緒）。 */
static char last_error[PCAP_ERRBUF_SIZE];

static void set_error(const char* msg) {
  if (!msg || !msg[0]) msg = "unknown libpcap error";
  snprintf(last_error, sizeof(last_error), "%s", msg);
}

static void clear_error(void) { last_error[0] = '\0'; }

/* 小端序寫入（next 的回傳格式固定 little-endian，與主機序無關）。 */
static void put_u32le(uint8_t* p, uint32_t v) {
  p[0] = (uint8_t)(v & 0xff);
  p[1] = (uint8_t)((v >> 8) & 0xff);
  p[2] = (uint8_t)((v >> 16) & 0xff);
  p[3] = (uint8_t)((v >> 24) & 0xff);
}

static void put_u64le(uint8_t* p, uint64_t v) {
  put_u32le(p, (uint32_t)(v & 0xffffffffu));
  put_u32le(p + 4, (uint32_t)(v >> 32));
}

/* 列舉擷取介面：回傳每列 "name\tdescription" 的字串（description 可空）。
 * 失敗回空字串並設定 last_error。 */
LEAN_EXPORT lean_obj_res leanai_packet_list_devices(lean_obj_arg w) {
  (void)w;
  clear_error();
  char errbuf[PCAP_ERRBUF_SIZE];
  errbuf[0] = '\0';
  pcap_if_t* all = NULL;
  if (pcap_findalldevs(&all, errbuf) != 0) {
    set_error(errbuf);
    return lean_io_result_mk_ok(lean_mk_string(""));
  }
  size_t cap = 1024, len = 0;
  char* buf = (char*)malloc(cap);
  if (!buf) {
    pcap_freealldevs(all);
    set_error("out of memory");
    return lean_io_result_mk_ok(lean_mk_string(""));
  }
  buf[0] = '\0';
  for (pcap_if_t* d = all; d; d = d->next) {
    const char* name = d->name ? d->name : "";
    const char* desc = d->description ? d->description : "";
    size_t need = strlen(name) + 1 + strlen(desc) + 1 + 1; /* name \t desc \n \0 */
    if (len + need > cap) {
      while (len + need > cap) cap *= 2;
      char* nb = (char*)realloc(buf, cap);
      if (!nb) {
        free(buf);
        pcap_freealldevs(all);
        set_error("out of memory");
        return lean_io_result_mk_ok(lean_mk_string(""));
      }
      buf = nb;
    }
    /* description 內的 \t / \n 換成空白，避免破壞逐列解析。 */
    int n = snprintf(buf + len, cap - len, "%s\t", name);
    len += (size_t)n;
    for (const char* s = desc; *s; s++) {
      buf[len++] = (*s == '\t' || *s == '\n' || *s == '\r') ? ' ' : *s;
    }
    buf[len++] = '\n';
    buf[len] = '\0';
  }
  pcap_freealldevs(all);
  lean_obj_res res = lean_io_result_mk_ok(lean_mk_string(buf));
  free(buf);
  return res;
}

/* 開啟即時擷取：iface 為空字串時用 pcap_findalldevs 的第一個介面
 * （pcap_lookupdev 已 deprecated）。
 * 成功回傳 handle（pcap_t*），失敗回 0 並設定 last_error（含 errbuf 內容）。 */
LEAN_EXPORT lean_obj_res leanai_packet_open_live(b_lean_obj_arg iface,
                                                  uint32_t snaplen,
                                                  uint8_t promisc,
                                                  uint32_t timeout_ms,
                                                  lean_obj_arg w) {
  (void)w;
  clear_error();
  char errbuf[PCAP_ERRBUF_SIZE];
  errbuf[0] = '\0';
  const char* dev = lean_string_cstr(iface);
  char devbuf[256];
  if (!dev[0]) {
    pcap_if_t* all = NULL;
    if (pcap_findalldevs(&all, errbuf) != 0 || !all) {
      set_error(errbuf[0] ? errbuf : "找不到擷取介面");
      if (all) pcap_freealldevs(all);
      return lean_io_result_mk_ok(lean_box_uint64(0));
    }
    snprintf(devbuf, sizeof(devbuf), "%s", all->name);
    pcap_freealldevs(all);
    dev = devbuf;
  }
  pcap_t* p = pcap_open_live(dev, (int)snaplen, promisc ? 1 : 0,
                             (int)timeout_ms, errbuf);
  if (!p) {
    set_error(errbuf);
    return lean_io_result_mk_ok(lean_box_uint64(0));
  }
  return lean_io_result_mk_ok(lean_box_uint64((uint64_t)(uintptr_t)p));
}

/* 設定 BPF 過濾器（tcpdump 語法）：空字串直接成功（不過濾）。
 * 失敗回 false 並設定 last_error。 */
LEAN_EXPORT lean_obj_res leanai_packet_set_filter(uint64_t h,
                                                   b_lean_obj_arg filter,
                                                   lean_obj_arg w) {
  (void)w;
  clear_error();
  pcap_t* p = (pcap_t*)(uintptr_t)h;
  if (!p) {
    set_error("set_filter: handle is null");
    return lean_io_result_mk_ok(lean_box(0));
  }
  const char* expr = lean_string_cstr(filter);
  if (!expr[0]) return lean_io_result_mk_ok(lean_box(1));
  struct bpf_program prog;
  if (pcap_compile(p, &prog, expr, 1, PCAP_NETMASK_UNKNOWN) != 0) {
    set_error(pcap_geterr(p));
    return lean_io_result_mk_ok(lean_box(0));
  }
  int rc = pcap_setfilter(p, &prog);
  if (rc != 0) set_error(pcap_geterr(p));
  pcap_freecode(&prog);
  return lean_io_result_mk_ok(lean_box(rc == 0 ? 1 : 0));
}

/* 讀取下一個封包（pcap_next_ex）。回傳 ByteArray 格式：
 *   byte 0     status：0 = timeout（無封包，續等）、1 = packet、2 = error/EOF
 *   packet 時接著（皆 little-endian）：
 *   byte 1..8  ts_sec  u64
 *   byte 9..12 ts_usec u32
 *   byte 13..16 caplen u32（實際擷取長度）
 *   byte 17..20 origlen u32（線路上原始長度）
 *   byte 21..  封包資料（caplen bytes）
 * error 時設定 last_error。 */
LEAN_EXPORT lean_obj_res leanai_packet_next(uint64_t h, lean_obj_arg w) {
  (void)w;
  clear_error();
  pcap_t* p = (pcap_t*)(uintptr_t)h;
  if (!p) {
    set_error("next: handle is null");
    lean_object* out = lean_alloc_sarray(1, 1, 1);
    ((uint8_t*)lean_sarray_cptr(out))[0] = 2;
    return lean_io_result_mk_ok(out);
  }
  struct pcap_pkthdr* hdr = NULL;
  const u_char* data = NULL;
  int rc = pcap_next_ex(p, &hdr, &data);
  if (rc == 0) { /* timeout */
    lean_object* out = lean_alloc_sarray(1, 1, 1);
    ((uint8_t*)lean_sarray_cptr(out))[0] = 0;
    return lean_io_result_mk_ok(out);
  }
  if (rc != 1 || !hdr) { /* -1 error / -2 EOF */
    set_error(rc == -2 ? "end of capture" : pcap_geterr(p));
    lean_object* out = lean_alloc_sarray(1, 1, 1);
    ((uint8_t*)lean_sarray_cptr(out))[0] = 2;
    return lean_io_result_mk_ok(out);
  }
  size_t total = 21 + (size_t)hdr->caplen;
  lean_object* out = lean_alloc_sarray(1, total, total);
  uint8_t* q = (uint8_t*)lean_sarray_cptr(out);
  q[0] = 1;
  put_u64le(q + 1, (uint64_t)hdr->ts.tv_sec);
  put_u32le(q + 9, (uint32_t)hdr->ts.tv_usec);
  put_u32le(q + 13, (uint32_t)hdr->caplen);
  put_u32le(q + 17, (uint32_t)hdr->len);
  if (hdr->caplen > 0 && data) memcpy(q + 21, data, hdr->caplen);
  return lean_io_result_mk_ok(out);
}

/* 送出一個原始封包（pcap_sendpacket，L2 注入）。失敗回 false 並設定 last_error。 */
LEAN_EXPORT lean_obj_res leanai_packet_send(uint64_t h, b_lean_obj_arg data,
                                             lean_obj_arg w) {
  (void)w;
  clear_error();
  pcap_t* p = (pcap_t*)(uintptr_t)h;
  if (!p) {
    set_error("send: handle is null");
    return lean_io_result_mk_ok(lean_box(0));
  }
  size_t n = lean_sarray_size(data);
  if (n > 0x7fffffffu) {
    set_error("send: packet too large");
    return lean_io_result_mk_ok(lean_box(0));
  }
  int rc = pcap_sendpacket(p, (const u_char*)lean_sarray_cptr(data), (int)n);
  if (rc != 0) set_error(pcap_geterr(p));
  return lean_io_result_mk_ok(lean_box(rc == 0 ? 1 : 0));
}

/* 資料鏈結層型別（pcap_datalink，如 1 = Ethernet、0 = BSD loopback、
 * 113 = Linux cooked）。handle 無效時回 -1 並設定 last_error。 */
LEAN_EXPORT lean_obj_res leanai_packet_datalink(uint64_t h, lean_obj_arg w) {
  (void)w;
  clear_error();
  pcap_t* p = (pcap_t*)(uintptr_t)h;
  if (!p) {
    set_error("datalink: handle is null");
    return lean_io_result_mk_ok(lean_box_uint32((uint32_t)-1));
  }
  return lean_io_result_mk_ok(lean_box_uint32((uint32_t)pcap_datalink(p)));
}

/* 擷取統計：回傳 "recv drop ifdrop"（pcap_stats）。失敗回空字串。 */
LEAN_EXPORT lean_obj_res leanai_packet_stats(uint64_t h, lean_obj_arg w) {
  (void)w;
  clear_error();
  pcap_t* p = (pcap_t*)(uintptr_t)h;
  if (!p) {
    set_error("stats: handle is null");
    return lean_io_result_mk_ok(lean_mk_string(""));
  }
  struct pcap_stat st;
  if (pcap_stats(p, &st) != 0) {
    set_error(pcap_geterr(p));
    return lean_io_result_mk_ok(lean_mk_string(""));
  }
  char buf[96];
  snprintf(buf, sizeof(buf), "%u %u %u", st.ps_recv, st.ps_drop, st.ps_ifdrop);
  return lean_io_result_mk_ok(lean_mk_string(buf));
}

/* 關閉擷取 handle（pcap_close）。handle 為 0 時無動作。 */
LEAN_EXPORT lean_obj_res leanai_packet_close(uint64_t h, lean_obj_arg w) {
  (void)w;
  pcap_t* p = (pcap_t*)(uintptr_t)h;
  if (p) pcap_close(p);
  return lean_io_result_mk_ok(lean_box(0));
}

/* 取得上一次的錯誤訊息（除錯用；無錯誤時為空字串）。 */
LEAN_EXPORT lean_obj_res leanai_packet_last_error(lean_obj_arg w) {
  (void)w;
  return lean_io_result_mk_ok(lean_mk_string(last_error));
}
