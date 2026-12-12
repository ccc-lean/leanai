import RPlot.Api
import Lean.Data.Json

/-! # RPlot.Interactive：互動式 HTML 圖表（roadmap8 #6，plotly 對應）

同一份 `Plot` 規格、第二種 render 目標：`Plot.toHtml` 產生自包含的
HTML 片段（內嵌 vanilla JS + SVG，零 CDN、離線可用），功能：

- hover tooltip：最近資料點（散佈點 / 折線頂點 / 長條）顯示數值與 series 名
- zoom：滾輪（以游標為中心）、拖曳框選；pan：Pan 模式或 Shift+拖曳
- Reset 按鈕 / 雙擊還原；縮放時軸刻度以 nice-ticks 重算
  （類別軸如 barplot 保留自訂標籤）
- 圖例點選切換 series（以顏色對應，matplot 的多色 series 直接可用）

片段不使用任何固定 `id`（script 以 `document.currentScript` 找自己的
容器），同一頁可放任意多張圖。片段內含靜態 SVG fallback：JS 被剝除的
環境（如 Jupyter 匯出的 ipynb 以 text/html 開啟時 script 可能被擋）
仍看得到靜態圖，互動則需在 colab / notebook / 瀏覽器直接開啟。

colab 用法（cell 裡印出片段即可，輸出區會以 HTML 渲染）：

```lean
import RPlot
#eval IO.println (RPlot.plot xs ys "b" "標題" |>.toHtml)
```

限制：`noAxes` 圖（pie）只渲染、不提供 hover/zoom；觸控 pinch 未支援
（Pan 模式單指拖曳可平移）；資料量大時每張圖重繪為整張 SVG 字串，
數千點內流暢，十萬點請用靜態 SVG。 -/
namespace RPlot

open Lean

private def finiteJson (f : Float) : Json :=
  if f == f && f != 1.0 / 0.0 && f != -1.0 / 0.0 then toJson f else Json.null

private def pchName : Pch → String
  | .circle => "circle" | .square => "square" | .triangleUp => "triangleUp"
  | .triangleDown => "triangleDown" | .cross => "cross" | .xmark => "xmark"
  | .diamond => "diamond" | .circleFill => "circleFill"
  | .squareFill => "squareFill" | .triangleFill => "triangleFill"
  | .diamondFill => "diamondFill"

private def primJson : Prim → Json
  | .point x y col pch cex => Json.mkObj
      [("t", "point"), ("x", finiteJson x), ("y", finiteJson y),
       ("col", col), ("pch", pchName pch), ("cex", finiteJson cex)]
  | .polyline xs ys col lty lwd => Json.mkObj
      [("t", "line"), ("xs", Json.arr (xs.map finiteJson)),
       ("ys", Json.arr (ys.map finiteJson)), ("col", col),
       ("lty", toJson lty), ("lwd", finiteJson lwd)]
  | .rect x0 x1 y0 y1 fill stroke => Json.mkObj
      [("t", "rect"), ("x0", finiteJson x0), ("x1", finiteJson x1),
       ("y0", finiteJson y0), ("y1", finiteJson y1),
       ("fill", fill), ("stroke", stroke)]
  | .seg x0 y0 x1 y1 col lty lwd => Json.mkObj
      [("t", "seg"), ("x0", finiteJson x0), ("y0", finiteJson y0),
       ("x1", finiteJson x1), ("y1", finiteJson y1), ("col", col),
       ("lty", toJson lty), ("lwd", finiteJson lwd)]
  | .abline a b col lty lwd => Json.mkObj
      [("t", "abline"), ("a", finiteJson a), ("b", finiteJson b),
       ("col", col), ("lty", toJson lty), ("lwd", finiteJson lwd)]
  | .ablineH h col lty lwd => Json.mkObj
      [("t", "ablineH"), ("h", finiteJson h), ("col", col),
       ("lty", toJson lty), ("lwd", finiteJson lwd)]
  | .ablineV v col lty lwd => Json.mkObj
      [("t", "ablineV"), ("v", finiteJson v), ("col", col),
       ("lty", toJson lty), ("lwd", finiteJson lwd)]
  | .text x y s col => Json.mkObj
      [("t", "text"), ("x", finiteJson x), ("y", finiteJson y),
       ("s", s), ("col", col)]
  | .polygon xs ys fill stroke => Json.mkObj
      [("t", "polygon"), ("xs", Json.arr (xs.map finiteJson)),
       ("ys", Json.arr (ys.map finiteJson)), ("fill", fill), ("stroke", stroke)]
  | .arrow x0 y0 x1 y1 col => Json.mkObj
      [("t", "arrow"), ("x0", finiteJson x0), ("y0", finiteJson y0),
       ("x1", finiteJson x1), ("y1", finiteJson y1), ("col", col)]

/-- 圖規格 → 前端資料 JSON（初始視窗取自 `makeAxis`，與靜態 SVG 一致）。 -/
def plotDataJson (p : Plot) : Json :=
  let (dx, dy) := dataBounds p
  let ax := makeAxis p.xlim dx p.xTicks
  let ay := makeAxis p.ylim dy p.yTicks
  let ticks (ts : Array (Float × String)) : Json :=
    if ts.isEmpty then Json.null
    else Json.arr (ts.map fun (v, lab) =>
      Json.mkObj [("v", finiteJson v), ("lab", lab)])
  Json.mkObj
    [("main", p.main), ("xlab", p.xlab), ("ylab", p.ylab),
     ("noAxes", toJson p.noAxes),
     ("view", Json.mkObj [("x0", finiteJson ax.lo), ("x1", finiteJson ax.hi),
                           ("y0", finiteJson ay.lo), ("y1", finiteJson ay.hi)]),
     ("xticks", ticks p.xTicks), ("yticks", ticks p.yTicks),
     ("prims", Json.arr (p.prims.map primJson)),
     ("legends", Json.arr (p.legends.map fun (pos, items) =>
       Json.mkObj [("pos", pos), ("items", Json.arr (items.map fun it =>
         Json.mkObj [("label", it.label), ("kind", it.kind), ("col", it.col),
                     ("pch", pchName it.pch), ("lty", toJson it.lty)]))]))]

/-- 內嵌前端 JS（vanilla，無相依）。以 `RPlotI.init(root, data)` 啟動；
    純函數（niceTicks/fmt）掛在 `RPlotI` 上供測試。 -/
def interactiveJs : String := r##"
var RPlotI = (function(){
"use strict";
function esc(s){return String(s).replace(/&/g,"&amp;").replace(/</g,"&lt;")
  .replace(/>/g,"&gt;").replace(/"/g,"&quot;");}
function fmt(v){
  if(v===null||v===undefined||!isFinite(v))return "";
  if(v===0)return "0";
  var a=Math.abs(v);
  if(a>=10000||a<0.001)return v.toPrecision(4).replace(/\.?0+e/,"e");
  return String(parseFloat(v.toPrecision(6)));
}
function niceTicks(lo,hi,n){
  n=n||5;
  if(!(hi>lo)){lo-=1;hi+=1;}
  var cell=(hi-lo)/n;
  var base=Math.pow(10,Math.floor(Math.log10(cell)));
  var unit=10*base;
  [base,2*base,5*base,10*base].forEach(function(c){if(c>=cell&&c<unit)unit=c;});
  var out=[],s=Math.floor(lo/unit),e=Math.ceil(hi/unit),i;
  for(i=s;i<=e;i++)out.push(i*unit);
  return out;
}
function dash(lty){
  switch(((lty%7)+7)%7){
    case 2:return "7,4";case 3:return "1.5,3";case 4:return "5,3,1.5,3";
    case 5:return "10,4";case 6:return "12,3,3,3";default:return "";
  }
}
function pointShape(cx,cy,r,col,pch){
  var f=esc(col),h=r*1.2;
  function poly(pts,fill){
    return '<polygon points="'+pts+'" '+(fill?'fill="'+f+'"':
      'fill="none" stroke="'+f+'" stroke-width="1.2"')+'/>';
  }
  switch(pch){
    case "circleFill":return '<circle cx="'+cx+'" cy="'+cy+'" r="'+r+'" fill="'+f+'"/>';
    case "square":return '<rect x="'+(cx-r)+'" y="'+(cy-r)+'" width="'+(2*r)+
      '" height="'+(2*r)+'" fill="none" stroke="'+f+'" stroke-width="1.2"/>';
    case "squareFill":return '<rect x="'+(cx-r)+'" y="'+(cy-r)+'" width="'+(2*r)+
      '" height="'+(2*r)+'" fill="'+f+'"/>';
    case "triangleUp":return poly(cx+","+(cy-h)+" "+(cx-h*0.9)+","+(cy+h*0.6)+
      " "+(cx+h*0.9)+","+(cy+h*0.6),false);
    case "triangleFill":return poly(cx+","+(cy-h)+" "+(cx-h*0.9)+","+(cy+h*0.6)+
      " "+(cx+h*0.9)+","+(cy+h*0.6),true);
    case "triangleDown":return poly(cx+","+(cy+h)+" "+(cx-h*0.9)+","+(cy-h*0.6)+
      " "+(cx+h*0.9)+","+(cy-h*0.6),false);
    case "diamond":return poly(cx+","+(cy-r*1.25)+" "+(cx+r*1.25)+","+cy+" "+
      cx+","+(cy+r*1.25)+" "+(cx-r*1.25)+","+cy,false);
    case "diamondFill":return poly(cx+","+(cy-r*1.25)+" "+(cx+r*1.25)+","+cy+" "+
      cx+","+(cy+r*1.25)+" "+(cx-r*1.25)+","+cy,true);
    case "cross":return '<path d="M'+(cx-r)+" "+cy+"H"+(cx+r)+"M"+cx+" "+(cy-r)+
      "V"+(cy+r)+'" stroke="'+f+'" stroke-width="1.2"/>';
    case "xmark":return '<path d="M'+(cx-r)+" "+(cy-r)+"L"+(cx+r)+" "+(cy+r)+
      "M"+(cx-r)+" "+(cy+r)+"L"+(cx+r)+" "+(cy-r)+'" stroke="'+f+'" stroke-width="1.2"/>';
    default:return '<circle cx="'+cx+'" cy="'+cy+'" r="'+r+
      '" fill="none" stroke="'+f+'" stroke-width="1.2"/>';
  }
}
var W=640,H=460,ML=80,MR=30,MT=50,MB=70;
var FONT="'PingFang TC','Microsoft JhengHei','Noto Sans CJK TC','Noto Sans TC',sans-serif";
function init(root,data){
  if(!root||!data)return;
  var stage=root.querySelector(".rp-stage");
  var tip=root.querySelector(".rp-tip");
  var toolbar=root.querySelector(".rp-toolbar");
  if(toolbar)toolbar.style.display="flex";
  var home={x0:data.view.x0,x1:data.view.x1,y0:data.view.y0,y1:data.view.y1};
  var view={x0:home.x0,x1:home.x1,y0:home.y0,y1:home.y1};
  var mode="zoom",hidden={},clipId="rpclip"+Math.random().toString(36).slice(2,9);
  function sx(x){return ML+(x-view.x0)/(view.x1-view.x0)*(W-ML-MR);}
  function sy(y){return H-MB-(y-view.y0)/(view.y1-view.y0)*(H-MT-MB);}
  function invX(px){return view.x0+(px-ML)/(W-ML-MR)*(view.x1-view.x0);}
  function invY(py){return view.y0+(H-MB-py)/(H-MT-MB)*(view.y1-view.y0);}
  function seriesName(col){
    var name="";
    (data.legends||[]).forEach(function(lg){lg.items.forEach(function(it){
      if(it.col===col)name=it.label;});});
    return name;
  }
  function primColor(pr){return pr.col||pr.fill||"";}
  function lineEl(x1,y1,x2,y2,col,lty,lwd){
    var d=dash(lty||1);
    return '<line x1="'+x1+'" y1="'+y1+'" x2="'+x2+'" y2="'+y2+'" stroke="'+
      esc(col)+'" stroke-width="'+(lwd||1)+'"'+(d?' stroke-dasharray="'+d+'"':"")+"/>";
  }
  function primSvg(pr){
    var i,pts,m;
    switch(pr.t){
      case "point":
        if(pr.x===null||pr.y===null)return "";
        return pointShape(sx(pr.x),sy(pr.y),3*(pr.cex||1),pr.col,pr.pch);
      case "line":
        m=Math.min(pr.xs.length,pr.ys.length);pts=[];
        for(i=0;i<m;i++){if(pr.xs[i]===null||pr.ys[i]===null)continue;
          pts.push(sx(pr.xs[i]).toFixed(2)+","+sy(pr.ys[i]).toFixed(2));}
        var d=dash(pr.lty);
        return '<polyline points="'+pts.join(" ")+'" fill="none" stroke="'+
          esc(pr.col)+'" stroke-width="'+(pr.lwd||1)+'"'+
          (d?' stroke-dasharray="'+d+'"':"")+"/>";
      case "rect":
        return '<rect x="'+Math.min(sx(pr.x0),sx(pr.x1))+'" y="'+
          Math.min(sy(pr.y0),sy(pr.y1))+'" width="'+Math.abs(sx(pr.x1)-sx(pr.x0))+
          '" height="'+Math.abs(sy(pr.y1)-sy(pr.y0))+'" fill="'+esc(pr.fill)+
          '" stroke="'+esc(pr.stroke)+'" stroke-width="0.8"/>';
      case "seg":return lineEl(sx(pr.x0),sy(pr.y0),sx(pr.x1),sy(pr.y1),pr.col,pr.lty,pr.lwd);
      case "abline":return lineEl(sx(view.x0),sy(pr.a+pr.b*view.x0),
        sx(view.x1),sy(pr.a+pr.b*view.x1),pr.col,pr.lty,pr.lwd);
      case "ablineH":return lineEl(sx(view.x0),sy(pr.h),sx(view.x1),sy(pr.h),pr.col,pr.lty,pr.lwd);
      case "ablineV":return lineEl(sx(pr.v),sy(view.y0),sx(pr.v),sy(view.y1),pr.col,pr.lty,pr.lwd);
      case "text":
        return '<text x="'+sx(pr.x)+'" y="'+sy(pr.y)+'" text-anchor="middle"'+
          ' font-size="12" font-family="'+FONT+'" fill="'+esc(pr.col)+'">'+
          esc(pr.s)+"</text>";
      case "polygon":
        m=Math.min(pr.xs.length,pr.ys.length);pts=[];
        for(i=0;i<m;i++){if(pr.xs[i]===null||pr.ys[i]===null)continue;
          pts.push(sx(pr.xs[i]).toFixed(2)+","+sy(pr.ys[i]).toFixed(2));}
        return '<polygon points="'+pts.join(" ")+'" fill="'+esc(pr.fill)+
          '" stroke="'+esc(pr.stroke)+'" stroke-width="1"/>';
      case "arrow":{
        var dx=sx(pr.x1)-sx(pr.x0),dy=sy(pr.y1)-sy(pr.y0);
        var len=Math.sqrt(dx*dx+dy*dy)||1,ul=dx/len,vl=dy/len;
        var bx=sx(pr.x1)-ul*10,by=sy(pr.y1)-vl*10;
        return lineEl(sx(pr.x0),sy(pr.y0),bx,by,pr.col,1,1.5)+
          '<polygon points="'+sx(pr.x1)+","+sy(pr.y1)+" "+(bx-vl*4)+","+(by+ul*4)+
          " "+(bx+vl*4)+","+(by-ul*4)+'" fill="'+esc(pr.col)+'"/>';}
      default:return "";
    }
  }
  function legendSvg(lg){
    var charW=7,rowH=20,padX=8,swW=26,maxLen=0;
    lg.items.forEach(function(it){maxLen=Math.max(maxLen,it.label.length);});
    var boxW=maxLen*charW+swW+2*padX,boxH=lg.items.length*rowH+8,x0,y0;
    switch(lg.pos){
      case "topleft":x0=ML+10;y0=MT+10;break;
      case "bottomright":x0=W-MR-10-boxW;y0=H-MB-10-boxH;break;
      case "bottomleft":x0=ML+10;y0=H-MB-10-boxH;break;
      case "top":x0=(ML+W-MR-boxW)/2;y0=MT+10;break;
      case "bottom":x0=(ML+W-MR-boxW)/2;y0=H-MB-10-boxH;break;
      case "left":x0=ML+10;y0=(MT+H-MB-boxH)/2;break;
      case "right":x0=W-MR-10-boxW;y0=(MT+H-MB-boxH)/2;break;
      default:x0=W-MR-10-boxW;y0=MT+10;
    }
    var out='<rect x="'+x0+'" y="'+y0+'" width="'+boxW+'" height="'+boxH+
      '" fill="white" stroke="black"/>';
    lg.items.forEach(function(it,i){
      var cy=y0+14+i*rowH,off=hidden[it.col]?' opacity="0.35"':"";
      var sw=it.kind==="p"?pointShape(x0+padX+8,cy,4.5,it.col,it.pch)
        :lineEl(x0+padX,cy,x0+padX+swW-8,cy,it.col,it.lty,1.5);
      out+='<g class="rp-legend-item" data-col="'+esc(it.col)+
        '" style="cursor:pointer"'+off+"><title>點選切換顯示</title>"+sw+
        '<text x="'+(x0+padX+swW)+'" y="'+(cy+4)+'" font-size="12" font-family="'+
        FONT+'">'+esc(it.label)+"</text></g>";
    });
    return out;
  }
  function axisTicks(custom,lo,hi){
    if(custom)return custom.filter(function(t){return t.v>=lo&&t.v<=hi;});
    return niceTicks(lo,hi).filter(function(v){return v>=lo&&v<=hi;})
      .map(function(v){return {v:v,lab:fmt(v)};});
  }
  function textEl(x,y,s,anchor,size,extra){
    return '<text x="'+x+'" y="'+y+'" text-anchor="'+anchor+'" font-size="'+size+
      '" font-family="'+FONT+'"'+(extra||"")+">"+esc(s)+"</text>";
  }
  function draw(hover){
    var out=[];
    out.push('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 '+W+" "+H+
      '" style="width:100%;height:auto;display:block;background:#fff;touch-action:none">');
    out.push('<defs><clipPath id="'+clipId+'"><rect x="'+ML+'" y="'+MT+
      '" width="'+(W-ML-MR)+'" height="'+(H-MT-MB)+'"/></clipPath></defs>');
    out.push(textEl(W/2,30,data.main,"middle",18));
    out.push(textEl((ML+W-MR)/2,H-18,data.xlab,"middle",14));
    out.push(textEl(22,(MT+H-MB)/2,data.ylab,"middle",14,
      ' transform="rotate(-90 22 '+((MT+H-MB)/2)+')"'));
    if(!data.noAxes){
      axisTicks(data.xticks,view.x0,view.x1).forEach(function(t){
        out.push(lineEl(sx(t.v),MT,sx(t.v),H-MB,"#e5e7eb",1,1));
        out.push(lineEl(sx(t.v),H-MB,sx(t.v),H-MB+5,"black",1,1));
        out.push(textEl(sx(t.v),H-MB+20,t.lab,"middle",12));
      });
      axisTicks(data.yticks,view.y0,view.y1).forEach(function(t){
        out.push(lineEl(ML,sy(t.v),W-MR,sy(t.v),"#e5e7eb",1,1));
        out.push(lineEl(ML-5,sy(t.v),ML,sy(t.v),"black",1,1));
        out.push(textEl(ML-8,sy(t.v)+4,t.lab,"end",12));
      });
      out.push(lineEl(ML,H-MB,W-MR,H-MB,"black",1,1));
      out.push(lineEl(ML,MT,ML,H-MB,"black",1,1));
    }
    out.push('<g clip-path="url(#'+clipId+')">');
    data.prims.forEach(function(pr){
      if(!hidden[primColor(pr)])out.push(primSvg(pr));
    });
    if(hover)out.push('<circle cx="'+sx(hover.x)+'" cy="'+sy(hover.y)+
      '" r="6" fill="none" stroke="#111" stroke-width="1.5"/>');
    if(drag&&drag.box)out.push('<rect x="'+Math.min(drag.x0,drag.x1)+'" y="'+
      Math.min(drag.y0,drag.y1)+'" width="'+Math.abs(drag.x1-drag.x0)+
      '" height="'+Math.abs(drag.y1-drag.y0)+
      '" fill="rgba(76,114,176,0.15)" stroke="#4C72B0" stroke-dasharray="4,3"/>');
    out.push("</g>");
    (data.legends||[]).forEach(function(lg){out.push(legendSvg(lg));});
    out.push("</svg>");
    stage.innerHTML=out.join("");
    var items=stage.querySelectorAll(".rp-legend-item");
    for(var i=0;i<items.length;i++)(function(el){
      el.addEventListener("click",function(ev){
        ev.stopPropagation();
        var c=el.getAttribute("data-col");
        hidden[c]=!hidden[c];draw(null);hideTip();
      });
    })(items[i]);
  }
  function hideTip(){if(tip)tip.style.display="none";}
  function hoverPoints(){
    var pts=[];
    data.prims.forEach(function(pr){
      if(hidden[primColor(pr)])return;
      var i,m;
      if(pr.t==="point"&&pr.x!==null&&pr.y!==null)
        pts.push({x:pr.x,y:pr.y,col:pr.col,label:seriesName(pr.col)});
      else if(pr.t==="line"){
        m=Math.min(pr.xs.length,pr.ys.length);
        for(i=0;i<m;i++)if(pr.xs[i]!==null&&pr.ys[i]!==null)
          pts.push({x:pr.xs[i],y:pr.ys[i],col:pr.col,label:seriesName(pr.col)});
      }else if(pr.t==="rect"){
        var cx=(pr.x0+pr.x1)/2,lab="";
        (data.xticks||[]).forEach(function(t){
          if(Math.abs(t.v-cx)<Math.abs(pr.x1-pr.x0))lab=t.lab;});
        pts.push({x:cx,y:Math.max(pr.y0,pr.y1),col:pr.fill,label:lab,
          bar:true,y0:Math.min(pr.y0,pr.y1)});
      }
    });
    return pts;
  }
  function pos(ev){
    var r=stage.getBoundingClientRect();
    return {px:(ev.clientX-r.left)/r.width*W,py:(ev.clientY-r.top)/r.height*H,
      rx:ev.clientX-r.left,ry:ev.clientY-r.top,rw:r.width};
  }
  function inPlot(p){return p.px>=ML&&p.px<=W-MR&&p.py>=MT&&p.py<=H-MB;}
  var drag=null;
  stage.addEventListener("mousemove",function(ev){
    var p=pos(ev);
    if(drag){
      if(drag.box){drag.x1=p.px;drag.y1=p.py;draw(null);}
      else{
        var dx=invX(p.px)-invX(drag.px),dy=invY(p.py)-invY(drag.py);
        view.x0-=dx;view.x1-=dx;view.y0-=dy;view.y1-=dy;
        drag.px=p.px;drag.py=p.py;draw(null);
      }
      hideTip();return;
    }
    if(data.noAxes||!inPlot(p)){hideTip();draw(null);return;}
    var best=null,bd=1e18;
    hoverPoints().forEach(function(pt){
      var ddx=sx(pt.x)-p.px,ddy=sy(pt.y)-p.py,d=ddx*ddx+ddy*ddy;
      if(d<bd){bd=d;best=pt;}
    });
    if(!best||bd>1600){hideTip();draw(null);return;}
    draw(best);
    if(tip){
      var head=best.label?esc(best.label)+"<br>":"";
      tip.innerHTML=head+(best.bar?"值: "+fmt(best.y)
        :"x: "+fmt(best.x)+"<br>y: "+fmt(best.y));
      tip.style.display="block";
      var flip=p.rx>p.rw*0.65;
      tip.style.left=flip?"":(p.rx+14)+"px";
      tip.style.right=flip?(p.rw-p.rx+14)+"px":"";
      tip.style.top=(p.ry+14)+"px";
    }
  });
  stage.addEventListener("mouseleave",function(){hideTip();if(!drag)draw(null);});
  stage.addEventListener("mousedown",function(ev){
    var p=pos(ev);
    if(data.noAxes||!inPlot(p))return;
    if(ev.target.closest&&ev.target.closest(".rp-legend-item"))return;
    ev.preventDefault();
    if(mode==="pan"||ev.shiftKey||ev.button===1)
      drag={box:false,px:p.px,py:p.py};
    else drag={box:true,x0:p.px,y0:p.py,x1:p.px,y1:p.py};
  });
  window.addEventListener("mouseup",function(){
    if(!drag)return;
    if(drag.box&&Math.abs(drag.x1-drag.x0)>6&&Math.abs(drag.y1-drag.y0)>6){
      var nx0=invX(Math.min(drag.x0,drag.x1)),nx1=invX(Math.max(drag.x0,drag.x1));
      var ny0=invY(Math.max(drag.y0,drag.y1)),ny1=invY(Math.min(drag.y0,drag.y1));
      view={x0:nx0,x1:nx1,y0:ny0,y1:ny1};
    }
    drag=null;draw(null);
  });
  stage.addEventListener("wheel",function(ev){
    if(data.noAxes)return;
    var p=pos(ev);
    if(!inPlot(p))return;
    ev.preventDefault();
    var f=Math.exp(ev.deltaY*0.0015);
    var cx=invX(p.px),cy=invY(p.py);
    var nx0=cx-(cx-view.x0)*f,nx1=cx+(view.x1-cx)*f;
    var ny0=cy-(cy-view.y0)*f,ny1=cy+(view.y1-cy)*f;
    if(nx1-nx0<1e-12||ny1-ny0<1e-12)return;
    view={x0:nx0,x1:nx1,y0:ny0,y1:ny1};
    hideTip();draw(null);
  },{passive:false});
  stage.addEventListener("dblclick",function(){
    view={x0:home.x0,x1:home.x1,y0:home.y0,y1:home.y1};draw(null);
  });
  if(toolbar){
    var btns=toolbar.querySelectorAll("button[data-mode]");
    for(var i=0;i<btns.length;i++)(function(b){
      b.addEventListener("click",function(){
        var m=b.getAttribute("data-mode");
        if(m==="reset"){
          view={x0:home.x0,x1:home.x1,y0:home.y0,y1:home.y1};draw(null);return;
        }
        mode=m;
        for(var j=0;j<btns.length;j++)
          btns[j].style.fontWeight=btns[j]===b?"700":"400";
      });
    })(btns[i]);
  }
  draw(null);
}
return {init:init,niceTicks:niceTicks,fmt:fmt,esc:esc};
})();
"##

/-- 互動 HTML 片段（自包含、無固定 id、多圖同頁安全、含靜態 SVG fallback）。
    以 `<!--rplot-i:start/end-->` 標記包住，colab 輸出與 ipynb 匯出靠它辨識。 -/
def Plot.toHtml (p : Plot) : String :=
  let data := (plotDataJson p).compress.replace "</" "<\\/"
  let suffix := toString (hash data)
  let fallback := (renderSvg p)
    |>.replace "id=\"plotarea\"" s!"id=\"plotarea-{suffix}\""
    |>.replace "url(#plotarea)" s!"url(#plotarea-{suffix})"
  "<!--rplot-i:start--><div class=\"rplot-i\" style=\"position:relative;" ++
  "max-width:640px;font-family:-apple-system,'Segoe UI','Noto Sans TC',sans-serif\">" ++
  "<div class=\"rp-toolbar\" style=\"display:none;gap:6px;align-items:center;" ++
  "margin:4px 0;font-size:12px;color:#6b7280\">" ++
  "<button type=\"button\" data-mode=\"zoom\" style=\"font-weight:700\">框選縮放</button>" ++
  "<button type=\"button\" data-mode=\"pan\">平移</button>" ++
  "<button type=\"button\" data-mode=\"reset\">還原</button>" ++
  "<span>滾輪縮放 · 拖曳框選 · Shift+拖曳平移 · 雙擊還原 · 點圖例切換</span></div>" ++
  "<div class=\"rp-stage\">" ++ fallback ++ "</div>" ++
  "<div class=\"rp-tip\" style=\"display:none;position:absolute;pointer-events:none;" ++
  "background:rgba(17,24,39,0.92);color:#fff;padding:6px 9px;border-radius:6px;" ++
  "font-size:12px;line-height:1.5;z-index:5\"></div>" ++
  "<script>" ++ interactiveJs ++
  "\nRPlotI.init(document.currentScript.parentElement," ++ data ++ ");</script>" ++
  "</div><!--rplot-i:end-->"

/-- 多張互動圖組成單頁 HTML（離線可開）。 -/
def renderInteractivePage (title : String) (plots : Array Plot) : String :=
  let cards := plots.map fun p =>
    "<section style=\"background:#fff;border:1px solid #ddd;border-radius:8px;" ++
    "padding:12px 16px;margin:0 auto 20px;max-width:700px\">" ++ p.toHtml ++ "</section>"
  "<!DOCTYPE html><html lang=\"zh-Hant\"><head><meta charset=\"utf-8\">" ++
  "<title>" ++ escapeXml title ++ "</title><style>" ++
  "body{font-family:'PingFang TC','Noto Sans TC','Microsoft JhengHei',sans-serif;" ++
  "margin:24px;background:#f5f5f5;}h1{font-size:22px;max-width:700px;margin:0 auto 16px;}" ++
  "</style></head><body><h1>" ++ escapeXml title ++ "</h1>" ++
  String.join cards.toList ++ "</body></html>"

/-- 把互動圖寫入 HTML 檔（可用瀏覽器開啟，離線可用）。 -/
def saveHtml (p : Plot) (path : String) : IO Unit :=
  IO.FS.writeFile path (renderInteractivePage (if p.main == "" then "RPlot" else p.main) #[p])

/-- 把多張互動圖寫入單頁 HTML 檔。 -/
def saveInteractivePage (title : String) (plots : Array Plot) (path : String) : IO Unit :=
  IO.FS.writeFile path (renderInteractivePage title plots)

end RPlot
