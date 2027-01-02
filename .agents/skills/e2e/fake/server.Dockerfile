FROM node:24-trixie-slim
CMD ["node", "-e", "const s=(q,r)=>r.end('ok');require('http').createServer(s).listen(8080);require('http').createServer(s).listen(3000);process.on('SIGTERM',()=>process.exit(0))"]
