// proxy that hides `version` from GET / (as some gateways do)
const http=require('http')
http.createServer((q,s)=>{const r=http.request({port:9200,path:q.url,method:q.method,headers:q.headers},p=>{let b=[];p.on('data',d=>b.push(d));p.on('end',()=>{let o=Buffer.concat(b);if(q.url==='/'){o=Buffer.from('{"name":"gw"}')};const h={...p.headers,'content-length':o.length};delete h['transfer-encoding'];s.writeHead(p.statusCode,h);s.end(o)})});q.pipe(r)}).listen(9201)
