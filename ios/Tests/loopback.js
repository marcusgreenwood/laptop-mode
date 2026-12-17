// Simulator only. Carry synthetic video and actual viewer packets over two
// local WebRTC peers without requesting screen capture or emitting OS events.
const stage = document.querySelector('#stage');
const video = document.querySelector('video');
const output = document.querySelector('pre');
const expected = ['↓ ShiftLeft 1', '↓ KeyA 1', '↑ KeyA 1', '↑ ShiftLeft 0',
                  'Hello 🌍', '↓ button 2', '↑ button 2',
                  '↓ button 0', 'Pointer moved', '↑ button 0', 'Scroll',
                  '↓ Escape 0', '↑ Escape 0', '↓ Enter 0', '↑ Enter 0',
                  '↓ ShiftLeft 1', '↓ Backquote 1', '↑ Backquote 1', '↑ ShiftLeft 0',
                  '↓ MetaLeft 8', '↓ Space 8', '↑ Space 8', '↑ MetaLeft 0',
                  '↓ MetaLeft 8', '↓ Tab 8', '↑ Tab 8', '↑ MetaLeft 0'];
for (const code of ['ArrowUp', 'ArrowDown', 'ArrowLeft', 'ArrowRight']) {
  expected.push('↓ ControlLeft 2', '↓ ' + code + ' 2', '↑ ' + code + ' 2', '↑ ControlLeft 0');
}
expected.push('↓ MetaLeft 8', '↓ Backquote 8', '↑ Backquote 8', '↑ MetaLeft 0',
              '↓ ControlLeft 2', '↓ MetaLeft 10', '↓ KeyF 10', '↑ KeyF 10', '↑ MetaLeft 2', '↑ ControlLeft 0');
const received = [];
function record(data) {
  let line;
  if (typeof data === 'string') {
    line = JSON.parse(data).text || data;
  } else {
    const bytes = new Uint8Array(data);
    const arrow = [2, 5].includes(bytes[0]) ? '↓' : '↑';
    switch (bytes[0]) {
      case 1: line = 'Pointer moved'; break;
      case 2: case 3: line = arrow + ' button ' + bytes[2]; break;
      case 4: line = 'Scroll'; break;
      case 5: case 6:
        line = arrow + ' ' + new TextDecoder().decode(bytes.subarray(4, 4 + bytes[3])) + ' ' + bytes[1];
        break;
      default: line = 'Unexpected packet';
    }
  }
  if (received.length > expected.length && line === 'Pointer moved' && received.at(-1) === line) return;
  received.push(line);
  const complete = received.length >= expected.length;
  const verdict = complete ? (expected.every((v,i) => v === received[i]) ? 'PASS' : 'FAIL') : 'Testing';
  output.textContent = verdict + ' • WebRTC input • ' + Math.min(received.length, expected.length)
    + '/' + expected.length + '\n' + received.slice(-7).join('\n');
  if (received.length > expected.length + 7) received.splice(expected.length, 1);
}

async function run() {
  history.replaceState(null, '', '/display/test');
  const zoom = createZoom(stage, video);
  const host = new RTCPeerConnection({iceServers: []});
  const viewer = new RTCPeerConnection({iceServers: []});
  const canvas = document.createElement('canvas');
  canvas.width = 640;
  canvas.height = 360;
  const ctx = canvas.getContext('2d');
  setInterval(() => {
    ctx.fillStyle = '#152743';
    ctx.fillRect(0, 0, 640, 360);
    ctx.fillStyle = '#73e6bc';
    ctx.fillRect(0, 350, (performance.now() / 8) % 640, 10);
  }, 100);
  const stream = canvas.captureStream(12);
  const sender = host.addTrack(stream.getVideoTracks()[0], stream);
  viewer.ontrack = e => { video.srcObject = e.streams[0]; };
  const transceiver = viewer.addTransceiver('video', {direction:'recvonly'});
  if (window.testDisplayStall) {
    transceiver.setCodecPreferences(RTCRtpReceiver.getCapabilities('video').codecs.filter(c => /h264/i.test(c.mimeType)));
  }
  const input = viewer.createDataChannel('input');
  host.ondatachannel = ({channel}) => {
    channel.binaryType = 'arraybuffer';
    channel.onmessage = e => {
      if (e.data === 'video-ready') {
        if (window.testHeartbeat) {
          window.acks = (window.acks || 0) + 1;
          if (window.acks === 3) output.textContent = '3 heartbeats • PASS\n' + output.textContent;
        }
        return;
      }
      if (e.data === 'request-keyframe') {
        if (window.testLongFreeze) return;
        if (window.testSenderFreeze) sender.replaceTrack(stream.getVideoTracks()[0]);
        if (window.testPlaybackStall || window.testSenderFreeze) video.requestVideoFrameCallback(() => {
          output.textContent = 'Playback resumed • PASS\n' + output.textContent;
        });
        return;
      }
      record(e.data);
    };
  };
  input.onopen = () => {
    installInput({stage, zoom,
      touchViewer:true, touchCursor:document.querySelector("#touchCursor"), softKeyboard:document.querySelector('textarea'),
      mode:()=> 'trackpad', send:inputSender(input)});
    document.querySelector('#connection').hidden = true;
  };
  async function signal(from, to, description) {
    const gathered = new Promise(resolve => {
      from.onicecandidate = e => { if (!e.candidate) resolve(); };
    });
    await from.setLocalDescription(description);
    if (from.iceGatheringState !== 'complete') await gathered;
    await to.setRemoteDescription(from.localDescription);
  }
  await signal(viewer, host, await viewer.createOffer());
  await signal(host, viewer, await host.createAnswer());
  if (window.testDisplayStall) {
    // Simulate a stalled presentation surface while actual RTP decoding continues.
    video.requestVideoFrameCallback(() => setTimeout(() => {
      const attached = video.srcObject;
      let emptied = false;
      video.addEventListener('emptied', () => { emptied = true; });
      const moves = setInterval(() => document.dispatchEvent(new Event('mousemove')), 300);
      const stall = target => {
        target.requestVideoFrameCallback = () => 999999;
        target.getVideoPlaybackQuality = () => ({totalVideoFrames:0, droppedVideoFrames:0});
        target.style.visibility = 'hidden';
      };
      let swaps = 0;
      document.addEventListener('duo-independent', () => {
        const layer = stage.querySelector('canvas:last-of-type');
        swaps++;
        if (swaps === 1) {
          clearInterval(moves); // The second stall happens with no user input.
          // Keep the transform forwarding normal video but suppress paint notifications.
          setTimeout(() => { layer.worker.onmessage = () => {}; }, 500);
          return;
        }
        setTimeout(() => {
          const ok = viewer.connectionState === 'connected' && input.readyState === 'open' &&
            !emptied && video.srcObject === attached && layer.style.opacity === '1' &&
            stage.querySelectorAll('canvas').length === 1 &&
            layer.style.transform === video.style.transform && !video.paused;
          output.textContent = 'H264 recovery x2 • ' + (ok ? 'PASS' : 'FAIL') + '\n' + output.textContent;
        }, 400);
      });
      stall(video);
    }, 1800));
  }
  if (window.testSenderFreeze) {
    video.requestVideoFrameCallback(() => setTimeout(async () => {
      await sender.replaceTrack(null);
      if (window.testLongFreeze) {
        const attached = video.srcObject;
        let emptied = false;
        video.addEventListener('emptied', () => { emptied = true; });
        const moves = setInterval(() => document.dispatchEvent(new Event('mousemove')), 500);
        setTimeout(async () => {
          clearInterval(moves);
          await sender.replaceTrack(stream.getVideoTracks()[0]);
          video.requestVideoFrameCallback(() => {
            const health = window.duoStreamHealth();
            const ok = viewer.connectionState === 'connected' && input.readyState === 'open' &&
              !emptied && video.srcObject === attached && health.repairs > 0 && health.replacements === 0;
            output.textContent = '12s freeze • no reset • ' + (ok ? 'PASS' : 'FAIL') + '\n' + output.textContent;
          });
        }, 12000);
      }
      output.textContent = 'Video sender stopped\n' + output.textContent;
      setTimeout(() => document.dispatchEvent(new Event('mousemove')), 1600);
    }, 1500));
  }
  if (window.testPlaybackStall) {
    video.requestVideoFrameCallback(() => setTimeout(() => {
      video.pause();
      output.textContent = 'Paused for recovery test\n' + output.textContent;
    }, 1800));
  }
  setTimeout(() => {
    if (received.length < expected.length) {
      output.textContent = 'Incomplete • ' + viewer.connectionState + ' • ' + input.readyState
        + ' • ' + video.videoWidth + 'px\n' + output.textContent;
    }
  }, 10000);
}
window.onerror = message => { output.textContent = message; };
run().catch(error => { output.textContent = error.message; });
