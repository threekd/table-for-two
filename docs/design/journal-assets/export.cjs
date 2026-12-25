const sharp=require('sharp'),fs=require('fs');
const dir='../../../mobile/assets/themes/journal/';
for(let d of ['thumb','detail','empty','paper','icons','brand'])fs.mkdirSync(dir+d,{recursive:true});
(async()=>{
let imgs=[];
for(let [index,ids] of [[1,10,14,3,22,25],[2,4,5,6,7,8],[9,11,12,13,15,16],[17,18,19,20,21,23],[24,26,27,28,29,30],[31,32,33,34,35,36],[1,2,3,4],[5,6,7,8]].entries()){
let src=sharp((index+1)+'.png'),{width,height}=await src.metadata(),cols=ids.length/2,w=width/cols,h=height/2;
for(let [k,id] of ids.entries()){
let {data,info}=await src.clone().extract({left:index===3&&k===2?986:Math.round(k%cols*w),top:k>=cols?h:0,width:index===3&&k===1?474:index===3&&k===2?550:Math.floor(w),height:h}).ensureAlpha().raw().toBuffer({resolveWithObject:true});
let l=w,r=0,t=h,b=0;
for(let i=3;i<data.length;i+=4){let x=(i>>2)%info.width,y=Math.floor((i>>2)/info.width);if(data[i]<12)data[i]=0;if(data[i]>80){l=Math.min(l,x);r=Math.max(r,x);t=Math.min(t,y);b=Math.max(b,y)}}
if(l<2||t<2||r>w-3||b>h-3) console.log(index+1,id,l,r,t,b);
let pic=sharp(data,{raw:info}).extract({left:l,top:t,width:r-l+1,height:b-t+1});
let buf=await pic.png().toBuffer();
let target=index<6?'detail':'empty';
await sharp(buf).webp({quality:92}).toFile(dir+target+'/'+id+'.webp');
if(index<6)await sharp(buf).resize(256,216,{fit:'inside'}).webp({quality:88}).toFile(dir+'thumb/'+id+'.webp');
let j=index<6?id-1:id+35;
imgs.push({input:await sharp(buf).resize(90,70,{fit:'contain',background:'#fff7f5'}).png().toBuffer(),left:j%6*92,top:Math.floor(j/6)*72});
}}
await sharp({create:{width:552,height:576,channels:3,background:'#fff7f5'}}).composite(imgs).png().toFile('preview.png');
})();
