// 从仓库直接加载播放模块。所有媒体、时间和远端响应均在内存里模拟。
// 在项目根目录运行 node windows/tests/offline.mjs。
import { resolve, join } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { readFileSync, existsSync } from 'node:fs';
const root = resolve(fileURLToPath(new URL('../../', import.meta.url)));
const source = join(root, 'windows', 'src', 'ui', 'js');
const assets = join(root, 'GTA6Radio', 'Resources');
if (!existsSync(join(source, 'audioEngine.js'))) throw new Error('未在项目目录找到播放模块');
// 固定电台时间轴在第 90 秒，排除系统时间恰好等于手动进度的偶然情况。
Date.now = () => 90000;
const handlers = new Map();
Object.defineProperty(globalThis,'navigator',{configurable:true,value:{mediaSession:{setActionHandler(k,f){handlers.set(k,f)}}}});
globalThis.window = {};
globalThis.location = { origin:'http://localhost' };
globalThis.Audio = class extends EventTarget {
  paused=true; currentTime=0; duration=180; volume=1; src='';
  pause(){this.paused=true}
  play(){this.paused=false;return Promise.resolve()}
  removeAttribute(k){if(k==='src')this.src=''}
  load(){this.currentTime=0}
};
const localFetch = async url => {
  if(!['/assets/gta_games_catalog.json','/assets/gtavi_data.json'].includes(url)) throw new Error('离线检查已阻止外部请求');
  const json = JSON.parse(readFileSync(join(assets,url.slice(8)), 'utf8').replace(/^\uFEFF/,''));
  return {ok:true,json:async()=>json};
};
globalThis.fetch = localFetch;
const load = file => import(pathToFileURL(join(source,file)).href);
const {loadMultiGameCatalog, mergeCatalogWithCustomStations, BUILT_IN_EPISODES} = await load('catalog.js');
const {segmentAtIndex, currentSegment} = await load('timeline.js');
const {RadioAudioController} = await load('audioEngine.js');
const catalog = await loadMultiGameCatalog();
const results=[];
const check = async (name,fn) => {
  try {const [ok,detail] = await fn();results.push(!!ok);console.log((ok?'通过  ':'待修  ')+name+'　'+detail)}
  catch(err){console.log('检查异常  '+name+'　'+err.message);results.push(false)}
  finally {globalThis.fetch=localFetch}
};
const clip=(id,localUrl=null)=>({id,title:id,duration:180,kind:'music',localUrl});
const station={id:'custom:test',gameID:'custom',isCustomStation:true,name:'测试台',shuffle:false,timedTracks:[]};
const game={id:'custom',stations:[station]};
const engine=()=>{
  const c=new RadioAudioController({games:[game],allStations:[station],defaultGame:game},{language:'zh',lastGameID:'custom',lastStationID:station.id,staticSFXEnabled:false,djCadence:'musicOnly'});
  c._ensureAudioGraph=()=>{};
  c._syncTimers=()=>{};
  c._scheduleAudioCtxSuspend=()=>{};
  return c;
};
const withEngine=async fn=>{const c=engine();try{return await fn(c)}finally{c.turnRadioOff()}};
await check('目录与图标',()=>{
  const all=catalog.allStations;const ids=new Set(all.map(s=>s.id));
  const icons=[...catalog.games,...all].map(s=>s.logoUrl.slice(8)).concat(BUILT_IN_EPISODES.map(ep=>'StationLogos/'+ep.artworkName+'.png'));
  const missing=icons.filter(f=>!existsSync(join(assets,f)));
  return [all.length>0&&ids.size===all.length&&!missing.length,catalog.games.length+' 部作品，'+ids.size+' 个不同电台，'+BUILT_IN_EPISODES.length+' 档播客，缺图 '+missing.length+' 张'];
});
await check('自建台界面暂停后续播',()=>withEngine(c=>{
  c.applyScanResult({localStations:{[station.id]:{tracks:[clip('本地','/api/media?id=1')]}}});
  c.tuneToStation(station,false);c.primaryDeck.currentTime=42;c.togglePlayPause();c.togglePlayPause();
  return [c.isPlaying&&c.primaryDeck.currentTime===42,'恢复位置 '+c.primaryDeck.currentTime+' 秒'];
}));
await check('播客暂停后续播',()=>withEngine(c=>{
  c.playEpisode({id:'pod',duration:180,title:'样本',localUrl:'/api/media?id=pod'});
  c.primaryDeck.currentTime=42;c._tick1s();c.togglePlayPause();c.togglePlayPause();c.primaryDeck.dispatchEvent(new Event('loadedmetadata'));
  return [c.isPlaying&&Math.abs(c.primaryDeck.currentTime-42)<1,'期望 42 秒，实际 '+c.primaryDeck.currentTime+' 秒'];
}));
await check('系统媒体键暂停自建台',()=>withEngine(c=>{
  c.applyScanResult({localStations:{[station.id]:{tracks:[clip('本地','/api/media?id=1')]}}});
  c.tuneToStation(station,false);c.primaryDeck.currentTime=42;c._tick1s();handlers.get('pause')();handlers.get('play')();c.primaryDeck.dispatchEvent(new Event('loadedmetadata'));
  return [c.isPlaying&&Math.abs(c.primaryDeck.currentTime-42)<1,'期望 42 秒，实际 '+c.primaryDeck.currentTime+' 秒'];
}));
await check('重扫后替换中间曲目',()=>{
  const s={...station,id:'custom:replace'};const at=id=>segmentAtIndex(s,{tracks:[clip('甲'),clip(id),clip('丙')]},'musicOnly',1).clip;
  at('乙');const result=at('丁');return [result.id==='丁','期望 丁，实际 '+result.id];
});
await check('完成缓存后采用离线地址',()=>{
  const s={...station,id:'custom:offline'};const at=url=>currentSegment(s,{tracks:[clip('甲',url)]},'musicOnly',0).clip;
  at(null);const result=at('/api/media?id=1');return [!!result.localUrl,result.localUrl?'找到离线地址':'仍使用旧曲目对象'];
});
await check('同名文件分属两个目录',()=>withEngine(c=>{
  c.config.useCustomRemoteSource=true;c.config.remoteManifestOrBaseURL='https://sample.invalid/catalog.json';
  c.remoteManifest={stations:[{id:'flash-fm',tracks:[{id:'p1',path:'disc1/01.m4a'},{id:'p2',path:'disc2/01.m4a'}]}]};
  c.applyScanResult({cachedStations:{'flash-fm':{tracks:[{relativePath:'disc1/01.m4a',localUrl:'/api/media?id=p1'}]}}});
  const stats=c.getStationStats('flash-fm');return [stats.cached===1&&!stats.lib.tracks[1].localUrl,'实际缓存 1 份，识别为 '+stats.cached+' 份'];
}));
await check('两次同步逆序返回',()=>withEngine(async c=>{
  const pending=[]; globalThis.fetch=async()=>new Promise(r=>pending.push(name=>r({ok:true,json:async()=>({stations:[{id:'flash-fm',continuous:{path:'live.m4a',title:name}}]})})));
  c.config.useCustomRemoteSource=true;c.config.remoteManifestOrBaseURL='https://sample.invalid/first.json';const first=c.syncCustomRemoteSource();
  c.config.remoteManifestOrBaseURL='https://sample.invalid/last.json';const last=c.syncCustomRemoteSource();
  pending[1]('新目录');await last;pending[0]('旧目录');await first;
  const title=c.getStationStats('flash-fm').lib.continuous.title;return [title==='新目录','期望 新目录，实际 '+title];
}));
const {favoriteCatalog, FavoriteWheel}=await load('favorites.js');
await check('跨作品收藏去重与自建台排序',()=>{
  const merged=mergeCatalogWithCustomStations(catalog,{customStations:[{id:'self',name:'自建',folderPath:'example'}]});
  const first=catalog.allStations[0],last=catalog.allStations.at(-1);
  const {stations,favorites}=favoriteCatalog(merged.games,[last.id,'self','missing',first.id,last.id]);
  const ids=favorites.map(x=>x.station.id);
  return [stations.size===catalog.allStations.length+1 && favorites[1]?.game.id==='custom' && ids.join()=== [last.id,'self',first.id].join(),ids.join(' → ')];
});
await check('轮盘分页与首尾循环',()=>{
  const wheel=Object.assign(Object.create(FavoriteWheel.prototype),{index:0,size:8,items:catalog.allStations.slice(0,17),renderFocus(){},renderPage(){}});
  wheel.focus(-1);const last=wheel.index;wheel.changePage(1);const first=wheel.index;wheel.changePage(1);
  return [last===16 && first===0 && wheel.index===8 && wheel.pages===3, '17 台分为 '+wheel.pages+' 页'];
});
const failed=results.filter(x=>!x).length;
console.log('合计 '+results.length+' 项，通过 '+(results.length-failed)+' 项，待修或异常 '+failed+' 项。');
process.exitCode=failed?1:0;
