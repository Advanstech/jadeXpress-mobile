import { readFile, writeFile } from 'node:fs/promises';

const [, , stepsPath] = process.argv;
if (!stepsPath) throw new Error('Usage: node cdp_session.mjs <steps.json>');

const steps = JSON.parse(await readFile(stepsPath, 'utf8'));

const targets = await (await fetch('http://localhost:9222/json/list')).json();
const target = targets.find((item) => item.type === 'page');
if (!target) throw new Error('No Chrome page target found on port 9222');

const socket = new WebSocket(target.webSocketDebuggerUrl);
await new Promise((resolve, reject) => {
  socket.onopen = resolve;
  socket.onerror = reject;
});

let nextId = 1;
const pending = new Map();

socket.onmessage = (event) => {
  const message = JSON.parse(event.data);
  if (!message.id || !pending.has(message.id)) return;
  const { resolve, reject } = pending.get(message.id);
  pending.delete(message.id);
  if (message.error) reject(new Error(message.error.message));
  else resolve(message.result);
};

function send(method, params = {}) {
  const id = nextId++;
  socket.send(JSON.stringify({ id, method, params }));
  return new Promise((resolve, reject) => pending.set(id, { resolve, reject }));
}

async function pause(ms) {
  await new Promise((resolve) => setTimeout(resolve, ms));
}

await send('Page.enable');
await send('Runtime.enable');

for (const step of steps) {
  const [action, ...args] = step;
  switch (action) {
    case 'metrics': {
      const [width, height, scale] = args.map(Number);
      await send('Emulation.setDeviceMetricsOverride', {
        width,
        height,
        deviceScaleFactor: scale,
        mobile: true,
        screenWidth: width,
        screenHeight: height,
      });
      break;
    }
    case 'ua':
      await send('Emulation.setUserAgentOverride', {
        userAgent:
          'Mozilla/5.0 (Linux; Android 14; Pixel 7) AppleWebKit/537.36 ' +
          '(KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36',
        platform: 'Linux armv8l',
      });
      break;
    case 'navigate':
      await send('Page.navigate', { url: args[0] });
      await pause(Number(args[1] ?? 4000));
      break;
    case 'wait':
      await pause(Number(args[0]));
      break;
    case 'capture': {
      const result = await send('Page.captureScreenshot', {
        format: 'png',
        fromSurface: true,
      });
      await writeFile(args[0], Buffer.from(result.data, 'base64'));
      console.log(`saved ${args[0]}`);
      break;
    }
    case 'click': {
      const [x, y] = args.map(Number);
      await send('Input.dispatchMouseEvent', {
        type: 'mousePressed',
        x,
        y,
        button: 'left',
        clickCount: 1,
      });
      await send('Input.dispatchMouseEvent', {
        type: 'mouseReleased',
        x,
        y,
        button: 'left',
        clickCount: 1,
      });
      await pause(Number(args[2] ?? 700));
      break;
    }
    case 'type':
      await send('Input.insertText', { text: args.join(' ') });
      await pause(300);
      break;
    case 'move': {
      const [x, y] = args.map(Number);
      await send('Input.dispatchMouseEvent', {
        type: 'mouseMoved',
        x,
        y,
        button: 'none',
      });
      await pause(Number(args[2] ?? 500));
      break;
    }
    case 'wheel': {
      const [x, y, deltaY] = args.map(Number);
      await send('Input.dispatchMouseEvent', {
        type: 'mouseWheel',
        x,
        y,
        deltaX: 0,
        deltaY,
        button: 'none',
      });
      await pause(Number(args[3] ?? 700));
      break;
    }
    case 'key': {
      const [key, code] = args;
      await send('Input.dispatchKeyEvent', {
        type: 'keyDown',
        key,
        code: code ?? key,
      });
      await send('Input.dispatchKeyEvent', {
        type: 'keyUp',
        key,
        code: code ?? key,
      });
      await pause(300);
      break;
    }
    case 'eval': {
      const result = await send('Runtime.evaluate', {
        expression: args.join(' '),
        returnByValue: true,
        awaitPromise: true,
      });
      console.log(JSON.stringify(result.result?.value ?? null, null, 2));
      break;
    }
    default:
      throw new Error(`Unknown step: ${action}`);
  }
}

socket.close();