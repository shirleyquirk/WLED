// Works every control of the built page in headless Chrome: node test/test_page.js [chrome]
// No packages: it talks to Chrome itself. Needs Node 22 or newer.
const {spawn}=require('child_process'),fs=require('fs'),os=require('os'),path=require('path');
const page=path.join(__dirname,'../page'),copy=path.join(page,'test-copy.html'),home=fs.mkdtempSync(path.join(os.tmpdir(),'page'));
// Runs inside the page, where these names live.
const work=async()=>{const wait=ms=>new Promise(r=>setTimeout(r,ms)),ch=(e,v,t)=>{e.value=v;e.dispatchEvent(new Event(t,{bubbles:true}))};let k=0,bad=0;
const all=()=>{for(const i of[0,1,2]){for(const e of document.querySelectorAll("#f input[type=range]")){ch(e,e.max,"input");draw(40);ch(e,e.min,"input");k++}draw(40);for(const e of document.querySelectorAll("#layer select[data-w]"))ch(e,1+k++%4,"input");draw(40)}for(let i=0;i<n*3;i++)if(!(treeColours[i]>=0))bad++};
for(let q=0;q<7;q++){$("patches"+q).click();all()}
$("patches0").click();for(let s=0;s<9;s++){ch($("s0"),s,"input");draw(40)}
for(let i=0;i<8;i++){document.querySelector(`[data-add="${i%4}"]`).click();draw(40)}
while(document.querySelector("[data-up]")&&k++%5)document.querySelector("[data-up]").click();all();const st=treeStages(at);
while(document.querySelector("[data-drop]")){document.querySelector("[data-drop]").click();draw(40)}
for(let i=0;i<9;i++)$("more").click();draw(40);const c=treeCount();while($("gone")){$("gone").click();draw(40)}
$("patches5").click();const c2=document.createElement("canvas");c2.width=c2.height=64;const g=c2.getContext("2d");g.fillStyle="#f00";g.fillRect(0,0,64,64);
const d=new DataTransfer;d.items.add(new File([await new Promise(r=>c2.toBlob(r))],"red.png",{type:"image/png"}));$("file").files=d.files;$("file").dispatchEvent(new Event("change",{bubbles:true}));await wait(500);draw(40);
return[bad===0&&st===11&&c===10&&treeFrame[0]===255&&treeFrame[1]===0,`${k} changes, ${bad} bad colours, ${st} stages, ${c} layers, picture's first cell ${treeFrame.slice(0,3)}`]};
fs.writeFileSync(copy,fs.readFileSync(path.join(page,'index.html'),'utf8').replace('}</script></body>',()=>'window.T='+work+'}</script></body>'));
const chrome=spawn(process.argv[2]||'google-chrome',['--headless=new','--no-sandbox','--disable-gpu','--user-data-dir='+home,'--remote-debugging-port=9333','file://'+copy],{stdio:'ignore'});
const end=(ok,say)=>{console.log(say);chrome.kill();fs.rmSync(copy,{force:true});process.exit(ok?0:1)};
setTimeout(()=>end(false,'no answer in 60 seconds'),60000);
(async()=>{let tab;while(!tab){await new Promise(r=>setTimeout(r,300));try{tab=(await(await fetch('http://127.0.0.1:9333/json')).json()).find(x=>x.type==='page')}catch{}}
const w=new WebSocket(tab.webSocketDebuggerUrl);await new Promise(r=>w.onopen=r);await new Promise(r=>setTimeout(r,2000));
w.onmessage=m=>{const r=JSON.parse(m.data).result,v=r?.result?.value;v?end(v[0],(v[0]?'page all good: ':'FAILED: ')+v[1]):end(false,JSON.stringify(r).slice(0,600))};
w.send(JSON.stringify({id:1,method:'Runtime.evaluate',params:{expression:'T()',awaitPromise:true,returnByValue:true}}))})();
