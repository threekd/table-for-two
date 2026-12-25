const fs=require('fs'),sharp=require('sharp'),dir='../../../mobile/assets/themes/journal/';
const svg=(name,w,h,body)=>fs.writeFileSync(dir+name+'.svg','<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 '+w+' '+h+'">'+body+'</svg>');
for(let s of `pot M4 10v7q0 3 4 3h8q4 0 4-3v-7M2 10h20M4 8Q5 5 12 5T20 8M10 5V3h4v2M1 13h3m16 0h3
table M4 5h16q2 0 2 2t-2 2H4Q2 9 2 7t2-2M8 9 4 20m12-11 4 11M7 14h10
book M12 7Q7 3 2 5v15q5-2 10 1 5-3 10-1V5q-5-2-10 2v14
journal M18 5H5Q3 5 3 7v12q0 2 2 2h13q2 0 2-2v-7M7 10h5M7 14h3M13 16l1-4 7-8 2 2-7 9z
search M17 10a7.2 7.2 0 1 1-14.4 0 7.2 7.2 0 1 1 14.4 0M15 15l7 7
star M12 2l3 7 7 .5-5 5 1 7-6-3.6L5 21l1.5-7L2 9l7-.5z
close M5 5l14 14M19 5 5 19
add M12 4v16M4 12h16
check M4 12l5 6L20 5
remove M4 12h16
more M4 12h.2m7.8 0h.2m7.8 0h.2
back M10 5l-7 7 7 7M3 12h18
right M9 5l7 7-7 7
down M5 9l7 7 7-7
up M5 15l7-7 7 7
next M15 5l7 7-7 7M2 12h19
heart M12 21C10 19 2 14 2 8 2 2 9 1 12 6 15 1 22 2 22 8 22 14 14 19 12 21Z
tag M3 3h9l10 10-9 9L3 12ZM7 7h1
filter M3 5h4m4 0h10M3 12h11m4 0h3M3 19h5m4 0h9M11 5a2 2 0 1 1-4 0 2 2 0 1 1 4 0M18 12a2 2 0 1 1-4 0 2 2 0 1 1 4 0M12 19a2 2 0 1 1-4 0 2 2 0 1 1 4 0
edit M3 21l1-5L17 3l4 4L8 20zM14 6l4 4
calendar M5 5h14q2 0 2 2v12q0 2-2 2H5q-2 0-2-2V7q0-2 2-2M8 3v4m8-4v4M3 10h18M8 14h.3m4 0h.3m4 0h.3M8 17h.3m4 0h.3
stats M3 21v-7h4v7zM10 21V9h4v12zM17 21V3h4v18z
camera M3 7h5l2-3h4l2 3h5v13H3ZM16 13a4 4 0 1 1-8 0 4 4 0 1 1 8 0
photo M3 4h18v16H3ZM4 17l5-5 4 4 3-3 5 5M17 8h.3
refresh M21 10a9 9 0 1 0-1 7M21 4v6h-6
warning M12 2 1 21h22ZM12 9v5m0 3v.3
info M22 12a10 10 0 1 1-20 0 10 10 0 1 1 20 0M12 8v.2M12 12v5
profile M16 7a4 4 0 1 1-8 0 4 4 0 1 1 8 0M4 21q0-7 8-7t8 7
home M2 11l10-9 10 9m-17-2v12h14V9M10 21v-7h4v7
list M8 6h13M8 12h13M8 18h13M3 6h.3M3 12h.3M3 18h.3
type M2 19 8 4l6 15M5 13h6M17 12q5-2 5 2v5m0-4q-7-1-5 3 2 2 5-1
timer M20 14a8 8 0 1 1-16 0 8 8 0 1 1 16 0M9 2h6m-3 0v4m0 4v4l3 2
bookmark M5 3h14v18l-7-4-7 4Z
link M9 15l6-6M7 10l-3 3q-5 7 4 8l4-3M12 6l4-3q9 1 4 8l-3 3
save M4 3h13l4 4v14H4ZM8 3v6h8V3M8 21v-7h9v7
trash M3 6h18M6 6l1 15h10l1-15M9 6V3h6v3M10 10v7m4-7v7
upload M12 16V2M6 8l6-6 6 6M3 15v6h18v-6
download M12 2v14M6 10l6 6 6-6M3 16v5h18v-5
server M3 3h18v7H3ZM3 14h18v7H3ZM7 6h1m-1 11h1
lock M5 10h14v11H5ZM8 10V7a4 4 0 0 1 8 0v3M12 14v3
exit M11 3H4v18h7M10 12h12l-5-5m5 5-5 5
wifi M2 8q10-9 20 0M5 12q7-6 14 0M9 16q3-3 6 0M12 20h.2
offline M2 2l20 20M2 8l2-2m5-2q7-2 13 4M5 12l3-2m7 0 4 2M9 16q3-3 6 0M12 20h.2
undo M4 4v7h7M4 11Q20-4 21 13q0 7-9 7
clock M22 12a10 10 0 1 1-20 0 10 10 0 1 1 20 0M12 6v6l4 2
moon M18 16Q6 16 9 3a10 10 0 1 0 12 13Z
sun M17 12a5 5 0 1 1-10 0 5 5 0 1 1 10 0M12 2v2m0 16v2M2 12h2m16 0h2M5 5l1 1m12 12 1 1M5 19l1-1M18 6l1-1
note M5 3h14v14l-4 4H5ZM9 8h6m-6 4h6m0 9v-4h4
copy M8 8h13v13H8ZM4 16H3V3h13v1
pin M7 3h10l-1 7 4 5H4l4-5zM12 15v7
eye M2 12Q12-3 22 12 12 27 2 12ZM15 12a3 3 0 1 1-6 0 3 3 0 1 1 6 0
scan M3 9V3h6m6 0h6v6M3 15v6h6m6 0h6v-6M3 12h18
send M2 10l20-7-7 19-4-8zM11 14 22 3
invite M11 7a4 4 0 1 1-8 0 4 4 0 1 1 8 0M1 21q0-7 6-7t6 7M18 6v9m-4-4h8
sort M6 21V3L2 7M18 3v18l4-4M10 6h4m-4 6h4m-4 6h4
checklist M3 6l2 2 4-5M12 6h9M3 17l2 2 4-5M12 17h9
bowl M2 10h20q-1 10-10 10T2 10M9 21h6M7 3l1 4m4-4 1 4
palette M21 10Q21 2 12 2a10 10 0 1 0 0 20q4 0 2-4-2-4 3-4 4 0 4-4M7 10h.2m4-4h.2m5 2h.2`.split('\n')){
let [k,d]=s.split(' ');svg('icons/'+k,24,24,'<path stroke="#391e16" stroke-linecap="round" stroke-linejoin="round" stroke-width="'+(k==='more'?3.6:1.85)+'" fill="none" d="'+s.slice(k.length+1)+'"/>')}
const path=(d,fill='none',stroke='#3b2019',width=3)=>'<path fill="'+fill+'" stroke="'+stroke+'" stroke-width="'+width+'" stroke-linecap="round" stroke-linejoin="round" d="'+d+'"/>';
const heart=path('M50 17C25 3 45 -4 50 5 55 -4 75 3 50 17Z','#ef4733','none');
for(let i=0;i<7;i++){
let both='';
for(let j=0;j<2;j++){
both+='<g transform="translate('+(3+j*46)+' 21)">'+path('M16 36v6q7 3 14 0v-6','#fff5dd')+path('M2 14Q1 6 8 7Q9 1 16 3Q23 -3 29 3Q37 1 38 7Q45 6 44 14Z','#fffcf6')+path('M1 13Q23 17 45 13Q45 39 23 39T1 13Z',j?'#ffceca':'#ffe1a9')+path('M6 28Q23 35 40 28','none',j?'#fa736a':'#fb8a21',4)+path('M10 25h1m24 0h1','none','#ff9383',4)+path(i===3?'M12 22q2-5 5 0m12 0q2-5 5 0':i===5?'M12 21q2 4 5 0m12 0q2 4 5 0':'M15 21h.2M31 21h.2','none','#381e13',i===2?6:3)+path(i===6?'M20 27q3-5 6 0':i===4?'M21 25a2 2 0 1 0 4 0 2 2 0 1 0-4 0':i===2||i===3?'M19 24h8q-4 10-8 0Z':'M20 24q3 4 6 0','#fc8978','#381e13',2.3)+'</g>'}
svg('brand/e'+i,100,67,both+[heart,heart,path('M35 8l5 4m-5 0 5-4m18-3 6 8m-7-1 8-6','none','#efad15'),path('M34 15l-6-6m18 2V4m15 11 7-6','none','#fa774f'),path('M44 7q3-10 11-3 3 4-5 7m0 5v.3'),path('M41 15q4-4 0-12m14 12q4-4 0-12','none','#ed967b'),path('M33 11Q53 0 65 5T42 12Q35 6 53 9T48 17')][i])}
svg('brand/word',186,42,path('M4 11Q18 5 34 7M20 9L12 35M40 21C35 11 22 34 28 34Q32 35 40 21Q33 43 49 27M48 34Q57 -2 61 6Q62 10 50 26C71 4 65 42 52 33L67 25Q85 -4 78 4Q56 44 80 30C95 19 87 15 81 24Q75 40 94 29M90 39Q103 1 108 6Q112 9 101 16M93 23L106 21M115 21C107 14 101 36 109 34Q117 32 114 22Q118 25 124 20L120 33Q127 17 132 21M136 10L159 7M148 9L141 34M153 23Q149 42 160 23Q156 45 170 22Q171 25 175 23C183 14 184 35 175 34Q168 33 176 21','none','#391e16',3.8));
let seed=41;const rand=()=> (seed=seed*16807%2147483647)/2147483647;
(async()=>{for(let i=0;i<32;i++){
let sheet=i<4,tape=i>=23&&i<29,edge=i>=29,round=i>=8&&i<16,w=sheet?512:round?240:480,h=sheet?512:round?180:edge?16:88;
let data=Buffer.alloc(w*h*4),c=sheet?[113,71,51]:tape?[[254,164,132],[249,183,141],[254,169,171],[255,210,98],[251,166,135],[249,156,111]][i-23]:[255,255,255];
for(let x=0;x<w;x++){
let ripple=Math.sin(x/13+i)*1.2+rand()*3;
for(let y=0;y<h;y++){
let u=x/w*2-1,v=y/h*2-1;
let n=rand(),inside=tape?Math.abs(u+v*.045)<.92+n*.045:round?u*u+v*v<.88+ripple*.02+n*.03:Math.abs(v+.09*u)<.73+ripple*.04+n*.06&&Math.abs(u)<.9+n*.07+Math.sin(y*.42)*.025;
let a=sheet?n**3*15+rand()*4:edge?y>ripple+rand()*5?255:0:inside?(tape?129:200)+rand()*36+12*Math.sin(x/11+y/23):0;
data.set([...c,a],(y*w+x)*4);
}}
await sharp(data,{raw:{width:w,height:h,channels:4}}).webp({lossless:true}).toFile(dir+'paper/'+i+'.webp')
}})()
