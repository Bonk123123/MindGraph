import { createServer } from 'node:http';

let redirectHits = 0;
let pendingRequests = 0;

const server = createServer(async (request, response) => {
  response.setHeader('Access-Control-Allow-Origin', '*');
  response.setHeader('Access-Control-Allow-Methods', 'GET, POST, OPTIONS');
  response.setHeader('Access-Control-Allow-Headers', 'authorization, content-type');

  if (request.method === 'OPTIONS') {
    response.writeHead(204).end();
    return;
  }

  const url = new URL(request.url, 'http://127.0.0.1:18374');
  switch (url.pathname) {
    case '/entries': {
      request.setEncoding('utf8');
      let body = '';
      for await (const chunk of request) body += chunk;
      const valid = request.method === 'POST' &&
        request.headers.authorization === 'Bearer browser-test-token' &&
        request.headers['content-type'] === 'application/json' &&
        body === JSON.stringify({ text: 'Тестовая запись' });
      if (valid) {
        response.writeHead(201, { 'Content-Type': 'application/json' });
        response.end(JSON.stringify({ text: 'Тестовая запись' }));
        return;
      }
      response.writeHead(400, { 'Content-Type': 'text/plain; charset=utf-8' });
      response.end('Invalid request\n');
      return;
    }
    case '/empty':
      response.writeHead(204).end();
      return;
    case '/query':
      if (request.headers.authorization !== undefined) {
        response.writeHead(400, { 'Content-Type': 'text/plain; charset=utf-8' });
        response.end('Unexpected authorization header\n');
        return;
      }
      response.writeHead(200, { 'Content-Type': 'application/json' });
      response.end(JSON.stringify({ q: url.searchParams.get('q') }));
      return;
    case '/unavailable':
      response.writeHead(503, { 'Content-Type': 'text/plain; charset=utf-8' });
      response.end('Service unavailable\n');
      return;
    case '/redirect':
      response.writeHead(307, { Location: '/redirect-target' }).end();
      return;
    case '/redirect-target':
      redirectHits++;
      response.writeHead(204).end();
      return;
    case '/stall':
    case '/stalled-error': {
      pendingRequests++;
      response.on('close', () => pendingRequests--);
      const isError = request.url === '/stalled-error';
      response.writeHead(isError ? 503 : 200, {
        'Content-Type': isError ? 'text/plain; charset=utf-8' : 'application/json',
      });
      response.write(isError ? 'Service unavailable\n' : '{');
      return;
    }
    case '/truncated':
      response.writeHead(200, {
        'Content-Type': 'application/json',
        'Content-Length': '32',
        Connection: 'close',
      });
      response.end('{');
      return;
    case '/state':
      response.writeHead(200, { 'Content-Type': 'application/json' });
      response.end(JSON.stringify({ redirectHits, pendingRequests }));
      return;
    case '/disconnect':
      request.socket.destroy();
      return;
    default:
      response.writeHead(404).end();
  }
});

server.listen(18374, '127.0.0.1', () => {
  console.log('Browser API fixture listening on http://127.0.0.1:18374');
});
