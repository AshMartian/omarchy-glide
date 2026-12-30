function mix(from,to,progress){return from+(to-from)*progress;}
function address(value) { var s=String(value||''); return /^0x[0-9a-f]+$/i.test(s) ? s : ''; }
function key(workspace) { return workspace ? String(workspace.address || workspace.id || workspace.name || '') : ''; }
function windows(snapshot) {
  var originX=Number(snapshot.origin&&snapshot.origin.x)||0,originY=Number(snapshot.origin&&snapshot.origin.y)||0;
  var workspace=key(snapshot.active);
  var result=(Array.isArray(snapshot.clients)?snapshot.clients:[]).filter(function(w) {
    return address(w.address) && key(w.workspace)===workspace && !w.floating && !w.hidden && w.mapped!==false && w.title!=='ash-turnstile-buffer';
  }).map(function(w){return {address:address(w.address),title:String(w.title||w.class||'Window').slice(0,256),app:String(w.class||'').slice(0,128),x:Number(w.at&&w.at[0])||0,y:Number(w.at&&w.at[1])||0,width:Math.max(100,Number(w.size&&w.size[0])||600),height:Math.max(80,Number(w.size&&w.size[1])||800),desktopX:(Number(w.at&&w.at[0])||0)-originX,desktopY:(Number(w.at&&w.at[1])||0)-originY,active:w.focusHistoryID===0};})
    .sort(function(a,b){return a.x-b.x||a.y-b.y;});
  var origin=result.length?result[0].x:0;
  result.forEach(function(window){window.x-=origin;});
  return result;
}
function layout(windows,width,height,gap,caption) {
  if(!windows.length)return [];
  width=Math.max(1,width);height=Math.max(1,height);
  function pack(scale) {
    var rows=[],row={cards:[],width:0,height:0};
    for(var i=0;i<windows.length;i++) {
      var w=windows[i].width*scale,h=windows[i].height*scale+caption;
      if(row.cards.length&&row.width+gap+w>width){rows.push(row);row={cards:[],width:0,height:0};}
      if(row.cards.length)row.width+=gap;
      row.cards.push({window:windows[i],x:row.width,width:w,height:h,previewHeight:h-caption});
      row.width+=w;row.height=Math.max(row.height,h);
    }
    rows.push(row);
    var total=rows.reduce(function(sum,r){return sum+r.height;},0)+gap*(rows.length-1);
    return {rows:rows,total:total,fits:total<=height&&rows.every(function(r){return r.width<=width;})};
  }
  var lo=.01,hi=1;
  for(var iteration=0;iteration<32;iteration++){var mid=(lo+hi)/2;if(pack(mid).fits)lo=mid;else hi=mid;}
  var result=pack(lo),out=[],y=Math.max(0,(height-result.total)/2);
  result.rows.forEach(function(row){var x=(width-row.width)/2;row.cards.forEach(function(card){card.x+=x;card.y=y+(row.height-card.height)/2;out.push(card);});y+=row.height+gap;});
  return out;
}
function ordered(windows,order) {
  var byAddress={},result=[]
  windows.forEach(function(window){byAddress[window.address]=window;})
  order.forEach(function(address){if(byAddress[address]){result.push(byAddress[address]);delete byAddress[address];}})
  windows.forEach(function(window){if(byAddress[window.address])result.push(window);})
  return result
}
function insert(order,address,index) {
  var next=order.filter(function(value){return value!==address;})
  next.splice(Math.max(0,Math.min(next.length,index)),0,address)
  return next
}
function nearest(slots,x,y) {
  var best=-1,distance=Infinity
  for(var i=0;i<slots.length;i++) {
    var s=slots[i],dx=x-(s.x+s.width/2),dy=y-(s.y+s.height/2)
    // Prefer the row under the pointer over a closer corner in another row.
    var outsideY=Math.max(s.y-y,0,y-s.y-s.height)
    var score=dx*dx+dy*dy+outsideY*outsideY*4
    if(score<distance){distance=score;best=i;}
  }
  return best
}
if(typeof module!=='undefined')module.exports={mix:mix,address:address,key:key,windows:windows,layout:layout,ordered:ordered,insert:insert,nearest:nearest};
