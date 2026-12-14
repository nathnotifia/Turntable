const assert = require("node:assert/strict");
const fs = require("node:fs");
const vm = require("node:vm");
const script = fs.readFileSync("Resources/player.js", "utf8");
let clicked = [], menu = [], dialog = [], playing = false;
const button = (id, textContent = "") => ({
    click: () => clicked.push(id), getClientRects: () => [1],
    getAttribute: () => "", textContent
});
const selectors = {
    ".title":{ textContent: "Night ✨" }, ".byline a": {textContent:"O'Brien"},
    "img#image":{src:"https://lh3.googleusercontent.com/cover=w60-h60"},
    "#play-pause-button button":button("toggle"),
    ".previous-button button":button("previous"), ".next-button button":button("next"),
    "#button-shape-like button":button("like"), "#button-shape-dislike button":button("dislike"),
    "ytmusic-menu-renderer button":button("openList"),
    "ytmusic-like-button-renderer":{getAttribute:()=>"LIKE"}
};
const bar = {querySelector: sel => sel.split(", ").map(s=>selectors[s]).find(Boolean)};
const media = {currentTime:53, duration:220, get paused(){return !playing}, playbackRate:1, readyState:4};
let notices=[], observe, disconnects=0;
const notice = msg => ({...button("notice",msg),querySelector:()=>null});
let avatar = "first";
const env = {crypto:require("node:crypto"),MutationObserver:class {
    constructor(f){observe=f}
    observe(){}
    disconnect(){disconnects++}
},setTimeout:()=>1, clearTimeout:()=>{},location:{origin:"https://music.youtube.com"},getComputedStyle:()=>({visibility:"visible"}),
    document:{
        querySelector: sel => sel === "ytmusic-player-bar" ? bar : sel.includes("settings-button") ? {src:avatar} : sel.includes("video") ? media : null,
        querySelectorAll: sel => sel==="ytmusic-add-to-playlist-renderer" ? dialog : sel.includes("toast") ? notices : menu
    }};
const evaluate = req => vm.runInNewContext(script.replace("__REQUEST__",()=>JSON.stringify(req)),env);
assert.equal(evaluate(null)[0],"S");
playing = true;
const data = evaluate(null);
assert.equal(data[0],"P");
const now = JSON.parse(data.slice(1));
assert.ok(now.scope);
assert.equal(JSON.parse(evaluate(null).slice(1)).scope, now.scope);
assert.equal(now.liked,true);
assert.equal(now.disliked,false);
assert.equal(now.artist,"O'Brien");
let track = now.track;
const send = (cmd,extra={}) => JSON.parse(evaluate({cmd,track,...extra}));
assert.equal(now.duration,220);
assert.equal(now.position,53);
assert.equal(now.speed,1);
assert.ok(send("seek",{track:"stale",seconds:125}).error);
assert.equal(media.currentTime,53);
assert.equal(send("seek",{seconds:125.75}).position,125.75);
assert.equal(media.currentTime,125.75);
assert.equal(send("seek",{seconds:-25}).position,0);
assert.equal(send("seek",{seconds:240}).position,219.9);
media.duration=Infinity;
assert.ok(send("seek",{seconds:5}).error);
assert.equal(media.currentTime,219.9);
media.duration=220;
assert.ok(send("like",{track:"stale"}).error);
assert.deepEqual(clicked,[]);
assert.equal(now.likeOff,false);
assert.ok(send("like",{scope:"other"}).error);
assert.deepEqual(clicked,[]);
for(const cmd of ["toggle","previous","next"]) send(cmd);
assert.equal(send("like").phase,"removingLike");
send("dislike");
assert.deepEqual(clicked,["toggle","previous","next","like","dislike"]);
const readState = () => JSON.parse(evaluate(null).slice(1));
selectors["ytmusic-like-button-renderer"].getAttribute=()=>null;
assert.equal(readState().likeOff,false);
assert.ok(send("like").error);
selectors["ytmusic-like-button-renderer"].getAttribute=()=>"INDIFFERENT";
assert.equal(readState().likeOff,true);
assert.equal(clicked.filter(id=>id==="like").length,1);
// Reproduce two clicks before the next poll. Safari has applied the
// first change but Turntable still has its original (unliked) snapshot.
let pressed = false;
const likeButton = selectors["#button-shape-like button"];
likeButton.getAttribute = key => key === "aria-pressed" ? String(pressed) : null;
likeButton.click = () => { clicked.push("like"); pressed = !pressed; };
const first = send("like",{scope:now.scope});
assert.equal(first.phase,"addingLike");
assert.equal(first.liked,false);
assert.equal(pressed,true);
const second = send("like",{scope:now.scope});
assert.equal(second.error,undefined);
assert.equal(second.phase,"removingLike");
assert.equal(pressed,false);
assert.equal(readState().likeOff,true);
assert.equal(clicked.filter(id=>id==="like").length,3);
console.log("Two thumbs-up clicks before a poll toggled on and off, one click each");
assert.equal(send("openList").phase,"menu");
assert.equal(send("menu").phase,"menu");
menu = [button("wrong","Remove from playlist"),button("save","Save to playlist")];
assert.equal(send("openList").phase,"reset");
assert.equal(send("menu").phase,"list");
assert.equal(clicked.at(-1),"save");
menu = [];
assert.equal(send("list").phase,"list");
const row = (name,index) => ({querySelector: s=> s==="button" ? button(index) :
   {textContent:s.startsWith("#title")? name : "12 songs"}});
dialog = [{...button("dialog"),querySelectorAll:()=>[row("Mine",0),row("🎶",1)],querySelector:()=>button("dismiss")}];
const rows = send("list").rows;
assert.equal(rows.length,2);
assert.ok(send("choose",{index:0,...rows[1]}).error);
assert.equal(clicked.at(-1),"save");
assert.ok(send("choose",{index:0, ticket:"stale-id",...rows[0],playlistID:"other"}).error);
avatar = "other";
assert.ok(send("choose",{index:0,ticket:"stale-tab",...rows[0],scope:now.scope}).error);
assert.equal(clicked.at(-1),"save");
assert.notEqual(JSON.parse(evaluate(null).slice(1)).scope,now.scope);
const poll = () => JSON.parse(evaluate(null).slice(1)).receipt;
notices = [notice("Added to 🎶")];
const chosen=send("choose",{ticket:"1",index:1,...rows[1]});
assert.equal(chosen.phase,"selected");
assert.equal(poll().status,"pending"); // a stale success must never count
notices=[notice("Added to a different playlist")];
observe();
assert.equal(poll().status,"pending");
notices=[notice("Added to 🎶  Undo")];
observe();
assert.equal(poll().status,"saved");
assert.equal(poll().ticket,"1");
assert.equal(disconnects,1);
for (const [text,expected] of [["Already in playlist","duplicate"],["Couldn't add song","failed"],["Saved to playlist","saved"],["Added to playlist: 🎶","saved"]]) {
  send("choose",{ticket:text,index:1,...rows[1]});
  assert.equal(poll().status,"pending");
  notices=[notice(text)];
  observe();
  assert.equal(poll().status,expected);
  assert.equal(poll().ticket,text);
}
assert.equal(clicked.at(-1),1);
send("cancel");
assert.equal(clicked.at(-1),"dismiss");
env.location.origin="https://example.org";
assert.equal(evaluate({cmd:"like",track}),"");
assert.equal(clicked.at(-1),"dismiss");
console.log("Player checks passed");

// The tab is hidden and returns no layout rectangles. Closed, previously
// rendered menus stay in the DOM and must not supply a save target.
env.location.origin="https://music.youtube.com";
env.document.hidden=true;
const host = opened => ({opened,hidden:false, style:{display:"none"},
    getAttribute: key=>key==="aria-hidden" ? "true" : null});
const hiddenItem = (id,open) => ({...button(id,"Save to playlist"),getClientRects:()=>[],
    closest:()=>host(open),querySelector:()=>button(id+"-link")});
const stale=hiddenItem("stale",false);
menu=[stale];
dialog=[];
assert.equal(send("openList").phase,"menu");
assert.equal(send("menu").phase,"menu");
menu=[stale,hiddenItem("current",true)];
assert.equal(send("menu").phase,"list");
assert.equal(clicked.at(-1),"current-link");
assert.ok(!clicked.includes("stale-link"));
const freshDialog={...button("popup"),getClientRects:()=>[],closest:()=>host(true),
 querySelectorAll:sel=>sel.startsWith("#playlists") ? [] : [row("Background",42)],
 querySelector:()=>button("close")};
dialog=[{...freshDialog,closest:()=>host(false),querySelectorAll:()=>[row("Stale",99)]},freshDialog];
const fresh=send("resume");
assert.equal(fresh.rows.length,1);
assert.equal(fresh.rows[0].name,"Background");
assert.equal(send("choose",{ticket:"background",index:0,...fresh.rows[0]}).phase,"selected");
assert.equal(clicked.filter(id=>id===42).length,1);
assert.ok(!clicked.includes(99));
notices=[{...notice("Added to Background"),getClientRects:()=>[]}];
observe();
assert.equal(poll().ticket,"background");
assert.equal(poll().status,"saved");
assert.equal(send("openList").phase,"reset");
assert.equal(clicked.at(-1),"close");
assert.equal(send("reset").phase,"reset");
assert.equal(clicked.filter(id=>id===42).length,1);
console.log("Hidden tab, zero layout, stale menu, background selection and cleanup passed");

// Home and search use the existing player's UI without switching tabs.
let priorText="before home", currentMatches=[], guide=[];
const field={value:priorText,focus(){},blur(){},dispatchEvent(){}};
env.Event=class {constructor(type){this.type=type}};
const box={querySelector:s=>s==="input#input"?field:null, querySelectorAll:()=>currentMatches,hasAttribute:()=>false};
const originalFind=env.document.querySelector;
env.document.querySelector=s=>s==="ytmusic-search-box"?box:s==="ytmusic-search-box input#input"?field:originalFind(s);
const originalAll=env.document.querySelectorAll;
env.document.querySelectorAll=s=>s.includes("guide-entry")?guide:originalAll(s);
selectors[".title"].textContent="";
assert.equal(evaluate(null)[0],"I");
const initial=readState();
const home = (cmd,params) => send(cmd,{scope:initial.scope,track:initial.track,...params});
const mix = (name,i)=>({...button("row"), querySelector:s=>s===".title"?{textContent:name}:button("mix"+i)});
guide=[mix("Focus",0),mix("Chill",1)];
assert.equal(home("playCollection",{index:0,name:"Chill"}).error,"Playlists changed. Pick again.");
assert.equal(home("playCollection",{index:1,name:"Chill"}).phase,"started");
assert.equal(clicked.at(-1),"mix1");
const hit=(id,name)=>({...button("row"),querySelector:s=>{
 if (s.includes("watch?"))return {textContent:name,getAttribute:()=>"watch?v="+id};
 if (s.includes("channel"))return {textContent:"Artist"};
 if (s==="ytmusic-play-button-renderer")return button("song-"+id);
 return null;
}});
env.KeyboardEvent=class {constructor(type,details){this.type=type; Object.assign(this,details)}};
const query="if I'm 🎵";
const actions=clicked.length;
assert.equal(home("searchMusic",{query}).phase,"searching");
assert.equal(field.value,query);
assert.equal(home("matches",{query}).phase,"searching");
currentMatches=[hit("123","Midnight"),hit("456","Morning")];
assert.equal(home("matches",{query}).phase,"searching");
assert.ok(home("playResult",{query,resultID:"456",name:"Midnight"}).error);
assert.equal(clicked.length,actions);
assert.ok(home("playResult",{query,resultID:"456",name:"Morning"}).error);
home("clearSearch");
assert.equal(field.value,priorText);
home("searchMusic",{query});
field.value="Someone typed in Safari";
home("clearSearch");
assert.equal(field.value,"Someone typed in Safari");
console.log("Idle Home, playlist selection, search, result identity and cleanup passed");

// Explore: click the existing shelf where possible. Otherwise load the real
// playlist page and wait for its own play control.
env.URL=URL;
env.URLSearchParams=URLSearchParams;
const mixID="RDTMAK_testPlaylist123456";
const mixRequest={name:"Discover Mix",playlistID:mixID};
let assignments=[], opened=false, shelf=true;
env.location.pathname="/";
env.location.assign=url=>assignments.push(url);
const titleControl=()=>({textContent:"Discover Mix"});
const shelfNode={...button("shelf"),querySelector:s=>s===".title"?titleControl():s.startsWith("a[")?{getAttribute:()=>"playlist?list="+mixID}:button("shelfPlay")};
const oldAll=env.document.querySelectorAll;
const oldFind=env.document.querySelector;
env.document.querySelectorAll=s=>s==="ytmusic-two-row-item-renderer"?(shelf?[shelfNode]:[]):oldAll(s);
env.document.querySelector=s=>s.startsWith("ytmusic-responsive-header-renderer")?
   (opened?{...button("header"),querySelector:q=>q.startsWith("h1")?titleControl():button("headerPlay")}:null):oldFind(s);
const localPicker=env.document[Symbol.for("Turntable.picker")];
localPicker.updated=0;
assert.deepEqual(readState().collections.mixes,[{name:"Discover Mix",id:mixID,art:""}]);
assert.ok(home("playMix",{...mixRequest,playlistID:"/bad"}).error);
assert.equal(home("playMix",mixRequest).phase,"started");
assert.equal(clicked.at(-1),"shelfPlay");
assert.equal(assignments.length,0);
shelf=false;
localPicker.updated=0;
assert.equal(readState().collections.mixes[0].id,mixID);
assert.equal(home("playMix",mixRequest).phase,"loadingMix");
assert.deepEqual(assignments,["/playlist?list="+mixID]);
env.location.pathname="/playlist";
env.location.search="?list=wrong";
opened=true;
assert.equal(home("waitMix",mixRequest).phase,"loadingMix");
assert.equal(clicked.at(-1),"shelfPlay");
env.location.search="?list="+mixID;
opened=false;
assert.equal(home("waitMix",mixRequest).phase,"loadingMix");
opened=true;
assert.equal(home("waitMix",mixRequest).phase,"started");
assert.equal(clicked.filter(e=>e==="headerPlay").length,1);
assert.equal(assignments.length,1);
console.log("Explore shelf, fallback, loading state, wrong destination and single play passed");

// Only current, editable playlist rows qualify. The open page is not a source.
selectors[".title"].textContent="Night ✨";
const listId="PL0123456789012345", videoId="abcdefgh123", entryId="one";
let sourceId=listId, videoNow=videoId, forcedEntry, automix=false;
const movie={getVideoData:()=>({video_id:videoNow})};
const removalItem=(entry=entryId,id=listId)=>({serviceEndpoint:{playlistEditEndpoint:{
  playlistId:id, actions:[{action:"ACTION_REMOVE_VIDEO",setVideoId:entry,removedVideoId:videoId}]
}}});
const createAnchor=(entry=entryId,editable=true)=>{
  const node={data:{playlistItemData:{videoId,playlistSetVideoId:entry},
    menu:{menuRenderer:{items:editable?[{menuServiceItemRenderer:removalItem(entry)}]:[]}}},
    closest:()=>null,querySelector:s=>s.includes("Action menu")?button("menu-"+entry):null};
  return {textContent:"Night ✨",getAttribute:()=>"watch?v="+videoId+"&list="+listId,closest:()=>node};
};
const anchor=createAnchor();
let anchors=[anchor];
const beforeFind=env.document.querySelector,beforeAll=env.document.querySelectorAll;
env.location.pathname="/playlist";
env.location.search="?list="+listId;
env.document.querySelector=s=>s==="#movie_player"?movie:
  s.includes("#automix-contents")?automix:
  s.includes("ytmusic-player-queue #contents")?{data:{videoId,navigationEndpoint:{watchEndpoint:{
     playlistId:sourceId,videoId,playlistSetVideoId:forcedEntry}}}}:
  s.includes("header-renderer h1")?{textContent:"Focus"}:beforeFind(s);
env.document.querySelectorAll=s=>s.includes("playlist-shelf-renderer")?anchors:
  s.includes('play-button-state="playing"')?[]:beforeAll(s);
dialog=[]; menu=[]; notices=[];
const liveState=readState();
const src=liveState.source;
assert.equal(src.name,"Focus");
assert.equal(src.entry,entryId);
const removalReq={track:src.track,scope:src.scope,source:src,ticket:"removal-1"};
playing=false; assert.equal(readState().source,undefined); playing=true;
for(const id of [undefined,"RDmix","LM","PLanother12345678"]){
  sourceId=id;
  assert.equal(readState().source,undefined);
}
sourceId=listId;
automix=true; assert.equal(readState().source,undefined); automix=false;
anchors=[createAnchor(entryId,false)]; assert.equal(readState().source,undefined);
anchors=[anchor,createAnchor("two")]; assert.equal(readState().source,undefined);
forcedEntry="two"; assert.equal(readState().source.entry,"two");
anchors=[anchor]; assert.equal(readState().source,undefined);
forcedEntry=undefined;
videoNow="otherid4567"; assert.equal(readState().source,undefined);
videoNow=videoId;
const startIndex=clicked.length;
assert.ok(send("remove",{...removalReq,scope:"other"}).error);
assert.ok(send("remove",{...removalReq,source:{...src,entry:"two"}}).error);
assert.ok(send("removeMenu",removalReq).error);
menu=[button("otherMenu","Remove from playlist")];
assert.ok(send("remove",removalReq).error);
assert.equal(clicked.length,startIndex);
menu=[];
assert.equal(send("remove",removalReq).phase,"removeMenu");
assert.equal(clicked.at(-1),"menu-one");
const removeControl=(label,entry,id)=>({...hiddenItem(label,true),textContent:label,data:removalItem(entry,id)});
menu=[removeControl("Remove from queue"),removeControl("Remove from playlist","two"),
  removeControl("Remove from playlist",entryId,"PLanother12345678")];
assert.equal(send("removeMenu",removalReq).phase,"removeMenu");
assert.equal(clicked.length,startIndex+1);
menu.push(removeControl("Remove from playlist"));
sourceId="PLanother12345678";
assert.ok(send("removeMenu",removalReq).error);
sourceId=listId;
assert.ok(send("removeMenu",removalReq).error); // Returning to the song cannot revive an invalidated click.
const liveMenu=menu;
menu=[];
assert.equal(send("remove",removalReq).phase,"removeMenu");
menu=liveMenu;
assert.ok(send("removeMenu",{...removalReq,ticket:"other"}).error);
assert.equal(clicked.length,startIndex+2);
notices=[notice("Removed from Focus")];
assert.equal(send("removeMenu",removalReq).phase,"removing");
assert.equal(clicked.at(-1),"Remove from playlist");
assert.ok(send("removeMenu",removalReq).error);
assert.equal(clicked.length,startIndex+3);
assert.equal(poll().status,"pending");
notices=[notice("Removed from queue"),notice("Removed from Summer"),notice("Added to Focus")];
observe();
assert.equal(poll().status,"pending");
notices=[notice("Removed from Focus Undo")];
observe();
assert.equal(poll().status,"removed");
assert.equal(readState().source,undefined);
console.log("Playlist source, editability, duplicates, stale targets, queue isolation, single removal and receipt passed");

const linkedGuide={...mix("Focus",0),data:{navigationEndpoint:{browseEndpoint:{browseId:"VL"+listId}}},
    querySelector:s=>s==="tp-yt-paper-item#item"?button("open-playlist-rows"):mix("Focus",0).querySelector(s)};
guide=[linkedGuide];
assert.equal(send("playCollection",{index:0,name:"Focus"}).phase,"started");
assert.deepEqual(clicked.slice(-2),["mix0","open-playlist-rows"]);
env.document.querySelectorAll=s=>s.includes('play-button-state="playing"')?guide:beforeAll(s);
const normalAll=env.document.querySelectorAll;
env.document.querySelectorAll=s=>s.includes("playlist-shelf-renderer")?anchors:normalAll(s);
sourceId=undefined;
anchors=[createAnchor("second-entry")];
assert.equal(readState().source.entry,"second-entry");
sourceId="RDamix";
assert.equal(readState().source,undefined);
console.log("Live sidebar launch, active source and conflicting queue checks passed");

// Browse the existing sidebar without starting a song. A delayed page must
// finish loading the target playlist before its links can be used.
const scopeNow = readState().scope;
const currentTrack = readState().track;
const listRequest={name:"Focus",scope:scopeNow,index:0,ticket:"firstPage",playlistID:listId};
const originalListFind=env.document.querySelector;
const originalListAll=env.document.querySelectorAll;
let trackRows=[],upcoming=[],headerName="Focus",timesScrolled=0;
const queueRoot={querySelectorAll:s=>s==="ytmusic-player-queue-item"?upcoming:[]};
const shelfRoot={querySelectorAll:s=>s==="ytmusic-responsive-list-item-renderer"?trackRows:[],
  querySelector:s=>s.includes("continuation")?{scrollIntoView:()=>timesScrolled++}:null};
env.document.querySelector=s=>s==="ytmusic-player-queue"?queueRoot:s==="ytmusic-playlist-shelf-renderer"?shelfRoot:
  s.startsWith("ytmusic-responsive-header-renderer h1")?{textContent:headerName}:originalListFind(s);
const listGuide={...linkedGuide,hasAttribute:()=>false,querySelector:s=>s.includes("tp-yt-paper-item")?
  button("sidebar-link"):linkedGuide.querySelector(s)};
env.document.querySelectorAll=s=>s==="ytmusic-guide-entry-renderer[play-button-state]"?[listGuide]:originalListAll(s);
const makeTrack=(id,title,artist,entry,list=listId)=>({
  ...button("item"),data:{playlistItemData:{playlistSetVideoId:entry}},
  querySelector:s=>s.includes("watch?")?{...button("link-"+entry,title),
    getAttribute:()=>"watch?v="+id+"&list="+list}:s.includes("channel/")?{textContent:artist}:
    s.includes("fixed-columns")?{textContent:"3:02"}:s.includes("img")?{src:"https://i.ytimg.com/song"}:
    s.includes("play-button-renderer")?button("play-"+entry):null});
env.location.pathname="/";
const beforeBrowse=clicked.length;
assert.ok(send("openTracks",{...listRequest,scope:"different"}).error);
assert.ok(send("openTracks",{...listRequest,name:"changed"}).error);
assert.equal(send("openTracks",listRequest).phase,"loadingTracks");
assert.equal(clicked.at(-1),"sidebar-link");
assert.equal(send("tracks",listRequest).phase,"loadingTracks");
trackRows=[makeTrack("aaaaaaaaaaa","Same title","First","first"),makeTrack("bbbbbbbbbbb","Same title","Second","second"),
  makeTrack("ccccccccccc","Other list","Other","third","PLelsewhere")];
env.location.pathname="/playlist";
env.location.search="?list=elsewhere";
assert.equal(send("tracks",listRequest).phase,"loadingTracks");
env.location.search="?list="+listId;
headerName="Old page";
assert.equal(send("tracks",listRequest).phase,"loadingTracks");
headerName="Focus";
const listing=send("tracks",listRequest);
assert.equal(listing.songs.length,2);
assert.equal(listing.songs[1].artist,"Second");
assert.equal(listing.songs[1].duration,"3:02");
assert.equal(listing.more,true);
assert.equal(send("moreTracks",{...listRequest,count:2}).phase,"loadingTracks");
assert.equal(timesScrolled,1);
trackRows.push(makeTrack("ddddddddddd","New song","Artist","more"));
assert.equal(send("moreTracks",{...listRequest,count:2}).songs.length,3);
const choice={...listRequest,resultID:listing.songs[1].id,query:"Same title"};
assert.ok(send("playListed",{...choice,ticket:"old"}).error);
trackRows.reverse();
assert.ok(send("playListed",choice).error);
trackRows.reverse();
assert.equal(clicked.length,beforeBrowse+1);
assert.equal(send("playListed",choice).phase,"started");
assert.equal(clicked.at(-1),"play-second");
console.log("Playlist navigation, pagination, matching playlist and duplicate titles passed");

const qRow=(id,name,selected=false)=>({...button("queue-"+id),data:{videoId:id},
  hasAttribute:key=>key==="selected"&&selected,
  querySelector:s=>s.includes("song-title")?{textContent:name}:s===".byline"?{textContent:"Artist"}:
    s.includes("play-button-renderer")?button("jump-"+id):null});
const queueReq={scope:scopeNow,track:currentTrack};
const activeRow=qRow(videoNow,"Night ✨",true);
const firstRow=qRow("11111111111","Hit"),secondRow=qRow("22222222222","Hit");
upcoming=[firstRow];
assert.equal(send("queue",queueReq).phase,"loadingTracks");
upcoming=[firstRow,activeRow];
assert.equal(send("queue",queueReq).phase,"loadingTracks");
upcoming=[qRow("previous","Previous"),activeRow,firstRow,secondRow];
const queueBefore=clicked.length;
const q=send("queue",queueReq);
assert.deepEqual(q.songs.map(i=>i.name),["Hit","Hit"]);
assert.equal(clicked.length,queueBefore);
const jump={...queueReq,query:q.songs[1].name,resultID:q.songs[1].id};
assert.ok(send("playQueued",{...jump,track:"stale"}).error);
assert.ok(send("playQueued",{...jump,scope:"stale"}).error);
upcoming=[qRow("previous","Previous"),activeRow,secondRow,firstRow];
assert.ok(send("playQueued",jump).error);
assert.equal(clicked.length,queueBefore);
upcoming=[qRow("previous","Previous"),activeRow,firstRow,secondRow];
assert.equal(send("playQueued",jump).phase,"started");
assert.equal(clicked.at(-1),"jump-22222222222");
assert.equal(clicked.length,queueBefore+1);
console.log("Up Next ordering, empty queue, same-title selection, stale and reshuffled queue passed");
assert.equal(listing.listID,listId);
assert.equal(listing.songs[0].video,"aaaaaaaaaaa");
assert.equal(listing.songs[1].entry,"second");
const beforeWrongList=clicked.length;
assert.ok(send("openTracks",{...listRequest,playlistID:"PLanother1234567890"}).error);
assert.equal(clicked.length,beforeWrongList);
const updatedLibrary=readState();
assert.deepEqual(updatedLibrary.libraryIDs,[listId]);
console.log("Cache identifiers, response ordering and wrong playlist rejection passed");

// The signed-in backup requires a results page. Autocomplete alone never
// supplies a playable result, even if its title is an exact match.
{
  const oldFind=env.document.querySelector;
  let pageRows=[], submissions=0;
  const searchRoot={querySelectorAll:s=>s.includes("chip")?[]:pageRows, querySelector:()=>null};
  env.document.querySelector=s=>s.startsWith("ytmusic-search-page")?searchRoot:oldFind(s);
  field.dispatchEvent=e=>{ if(e.type==="keydown" && e.key==="Enter")submissions++; };
  const search=(cmd,q,details={})=>send(cmd,{query:q,scope:readState().scope,...details});
  const setPage=q=>{env.location.pathname="/search"; env.location.search="?q="+encodeURIComponent(q)};
  const firstQuery="under the morning sun",secondQuery="bright skies";
  const originalValue=field.value;
  const count=clicked.length;
  pageRows=[hit("stale","Old query")];
  assert.equal(search("searchMusic",firstQuery).phase,"searching");
  currentMatches=[hit("sampleid001","Under The Morning Sun")];
  for (let i=0;i<20;i++) assert.equal(search("matches",firstQuery).phase,"searching");
  assert.equal(submissions,1);
  setPage(firstQuery);
  assert.equal(search("matches",firstQuery).phase,"searching");
  pageRows=[...Array.from({length:11},(_,i)=>hit("row"+i,"Other "+i)),...currentMatches];
  const morRows=search("matches",firstQuery).results;
  assert.equal(morRows.length,12);
  assert.equal(morRows[11].id,"sampleid001");
  assert.equal(clicked.length,count);
  assert.equal(search("searchMusic",secondQuery).phase,"searching");
  assert.equal(submissions,2);
  assert.ok(search("matches",firstQuery).error);
  assert.ok(search("playResult",firstQuery,{resultID:morRows[11].id,name:morRows[11].name}).error);
  setPage(secondQuery);
  assert.equal(search("matches",secondQuery).phase,"searching");
  pageRows=[hit("similar","Bright Skies Live"),hit("trackA","Bright Skies"),hit("trackB","Bright Skies")];
  const fullRows=search("matches",secondQuery).results;
  assert.deepEqual(fullRows.map(r=>r.id),["similar","trackA","trackB"]);
  assert.equal(search("playResult",secondQuery,{resultID:"trackB",name:"Bright Skies"}).phase,"started");
  assert.equal(clicked.at(-1),"song-trackB");
  assert.equal(clicked.length,count+1);
  assert.equal(field.value,originalValue);
  assert.equal(search("searchMusic",firstQuery).phase,"searching");
  field.value="Safari user edit";
  assert.ok(search("playResult",firstQuery,{resultID:morRows[11].id,name:morRows[11].name}).error);
  search("clearSearch",firstQuery);
  assert.equal(field.value,"Safari user edit");
  console.log("Safari backup rejects suggestions, stale results and edits in Safari");
}

// Run the shipped results parser against overview and filtered-page DOMs.
{
  const catalog = fs.readFileSync("Resources/catalog.js","utf8");
  const term = "silver tides horizon night";
  const link = (href,title,artist="",length="",excluded=false)=>({
    getAttribute:()=>href, textContent:title, closest:()=>({closest:()=>excluded,
      querySelector:s=>s.includes("channel/")?{textContent:artist}:s.includes("fixed-columns")?{textContent:length}:null})
  });
  const hitRow=(id,title,artist,duration)=>link("watch?v="+id,title,artist,duration);
  const original=hitRow("sampleid003","Silver Tides - The Horizon","Sound Room","7:02");
  const radio=hitRow("sampleid004","The Horizon (Radio Edit)","Silver Tides","3:00");
  const remix=hitRow("sampleid002","The Horizon (Coastline VIP Mix)","Silver Tides");
  const urls=["songs","videos"].map(kind=>"https://music.youtube.com/search?q=silver+tides+horizon+night&sp="+kind);
  const filters=[link(urls[0],"Songs"),link(urls[1],"Videos"),link("search?q=other&sp=bad","Songs")];
  let rows=[remix,radio,radio,link("https://example.org/watch?v=AAAAAAAAAAA","Bad"),
    link("watch?v=BBBBBBBBBBB","Autocomplete","","",true)];
  let empty=false;
  const source = {URL,URLSearchParams,location:{origin:env.location.origin,pathname:"/search",search:"?q=silver+tides+horizon+night"},
    document:{querySelectorAll:s=>s.includes("watch?")?rows:filters,querySelector:s=>s==="ytmusic-message-renderer"&&empty&&{textContent:"No results found"}}};
  const read=q=>vm.runInNewContext(catalog.replace("__QUERY__",()=>JSON.stringify(q)),source);
  assert.equal(read("different"),"");
  const overview=JSON.parse(read(term));
  assert.deepEqual(overview.pages,urls);
  assert.deepEqual(overview.items.map(t=>t.id),["sampleid002","sampleid004"]);
  source.location.search+="&sp=videos";
  rows=[original];
  const result=JSON.parse(read(term)).items[0];
  assert.equal(result.duration,"7:02");
  assert.equal(result.artist,"Sound Room");
  const before=assignments.length;
  const request={query:term,scope:readState().scope,resultID:result.id,name:result.name,ticket:"chosen"};
  assert.ok(send("playCatalog",{...request,scope:"wrong"}).error);
  assert.ok(send("playCatalog",{...request,resultID:"bad&v=other"}).error);
  assert.ok(send("playCatalog",{...request,ticket:""}).error);
  assert.equal(assignments.length,before);
  assert.equal(send("playCatalog",request).phase,"opening");
  assert.equal(assignments.at(-1),"/watch?v=sampleid003");
  assert.ok(send("playCatalog",request).error);
  assert.equal(assignments.length,before+1);
  assert.equal(field.value,"Safari user edit");
  rows=[]; filters.length=0;
  assert.equal(read(term),"");
  empty=true;
  assert.equal(JSON.parse(read(term)).empty,true);
  console.log("Direct results parser, mixed sources, duration, empty states and one-time Safari navigation passed");
}

// The selected row may be the only one drawn in a collapsed/background tab.
{
  let time = 100;
  env.Date = {now:()=>time};
  const request={...queueReq,ticket:"up-next-1"};
  const next=selectors[".next-button button"];
  const startClicks=clicked.length;
  const playerEntry=(videoId,title)=>({playlistPanelVideoRenderer:{
    videoId,title:{runs:[{text:title}]},shortBylineText:{runs:[{text:"Band"}]},
    lengthText:{simpleText:"3:50"},thumbnail:{thumbnails:[{width:80,url:"https://i.ytimg.com/cover"}]}}});
  const active=playerEntry(videoNow,"Night ✨");
  const one=playerEntry("11111111111","First");
  const two=playerEntry("22222222222","Second");
  const wrapped={playlistPanelVideoWrapperRenderer:{primaryRenderer:playerEntry("aaaaaaaaaaa","Song version"),
      counterpart:[{counterpartRenderer:active}]}};
  const future={playlistPanelVideoWrapperRenderer:{primaryRenderer:two}};
  let queue={items:[wrapped,one,future],selectedItemIndex:0};
  queueRoot.getState=()=>({queue});
  let indices=[];
  queueRoot.dispatch=action=>{assert.equal(action.type,"SET_INDEX");indices.push(action.payload)};
  upcoming=[activeRow];
  const response=send("queue",request);
  assert.deepEqual(response.songs.map(e=>e.name),["First","Second"]);
  assert.equal(response.songs[0].artist,"Band");
  assert.equal(response.songs[0].duration,"3:50");
  const pick={...request,resultID:response.songs[1].id,query:"Second"};
  queue.items=[wrapped,future,one];
  assert.ok(send("playQueued",pick).error);
  assert.deepEqual(indices,[]);
  queue.items=[wrapped,one,future];
  assert.equal(send("playQueued",pick).phase,"started");
  assert.deepEqual(indices,[2]);
  upcoming=[];
  assert.equal(send("queue",request).songs.length,2);
  assert.equal(clicked.length,startClicks);
  queue.selectedItemIndex=1;
  assert.equal(send("queue",request).phase,"loadingTracks");
  queue={items:[active],selectedItemIndex:0,automixItems:[
    {automixPreviewVideoRenderer:{content:{automixPlaylistVideoRenderer:two.playlistPanelVideoRenderer}}}]};
  assert.equal(send("queue",request).songs[0].name,"Second");
  queue.isAutoplayEnabled=false;
  assert.equal(send("queue",request).phase,"loadingTracks");
  next.disabled=true;
  assert.equal(send("queue",request).phase,"loadingTracks");
  time+=1200;
  assert.equal(send("queue",request).queueEnded,true);
  queue.isLoading=true;
  assert.equal(send("queue",request).phase,"loadingTracks");
  queue.isLoading=false;
  assert.equal(send("queue",request).phase,"loadingTracks");
  queue.items.push(one);
  assert.equal(send("queue",request).songs[0].name,"First");
  queue.items=[active];
  time+=2000;
  assert.equal(send("queue",request).phase,"loadingTracks");
  next.disabled=false;
  time+=1500;
  assert.equal(send("queue",request).phase,"loadingTracks");
  queueRoot.getState=()=>{throw new Error("Not available")};
  upcoming=[activeRow,firstRow];
  assert.equal(send("queue",request).songs.length,1);
  upcoming=[activeRow];
  assert.equal(send("queue",request).phase,"loadingTracks");
  delete queueRoot.getState;
  delete queueRoot.dispatch;
  delete env.Date;
  console.log("Collapsed queue, wrapped entries, autoplay, delayed loading, real end and shuffle protection passed");
}
