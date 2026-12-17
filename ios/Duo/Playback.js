// Installed hosts keep their session in a module closure. Associate the viewer's
// reliable channel with its own video track, without inspecting input messages.
(() => {
  if (!window.RTCPeerConnection) return;
  // Limit capture load without changing the Mac's desktop mode.
  // Only adapt this viewer's same-origin, JSON video negotiation requests.
  if (window.fetch && window.duoReducedBandwidth !== false) {
    const fetch = window.fetch.bind(window);
    window.fetch = (url, options) => {
      if (typeof url === 'string' && options?.method === 'POST' &&
          /^\/api\/(offer|sessions\/[^/]+\/(stream|display))$/.test(url) &&
          typeof options.body === 'string') {
        try {
          const request = JSON.parse(options.body);
          if (request && typeof request === 'object') {
            if (request.fps > 30) request.fps = 30;
            if (url === '/api/offer') {
              request.maxWidth = Math.min(request.maxWidth || 1440, 1440);
              request.maxHeight = Math.min(request.maxHeight || 1440, 1440);
            }
            if (url === '/api/offer' || request.updateBitrate) {
              request.maxBitrateMbps = Math.min(request.maxBitrateMbps || 5, 5);
            }
            // Respect explicit choices in the viewer. Override only the
            // automatic HEVC preference, keeping audio and geometry intact.
            if (url === '/api/offer' && !request.codec && request.preferredCodec === 'H265') {
              request.preferredCodec = 'H264';
            }
            options = {...options, body: JSON.stringify(request)};
          }
        } catch { /* Pass non-JSON requests through unchanged. */ }
      }
      return fetch(url, options);
    };
  }
  let peer;
  // Session-local counts only. Never log the hostname or any input data.
  const health = {interruptions: 0, repairs: 0, replacements: 0, swaps: 0};
  window.duoStreamHealth = () => ({...health});
  const note = type => document.dispatchEvent(new Event('duo-' + type));
  const proto = RTCPeerConnection.prototype;
  const create = proto.createDataChannel;
  proto.createDataChannel = function (...args) {
    const channel = create.apply(this, args);
    if (args[0] === 'input') {
      if (peer?.hadPicture) {
        health.replacements++;
        note('replacement');
      }
      peer = {pc: this, channel, hadPicture: false};
      let interrupted = false;
      this.addEventListener('connectionstatechange', () => {
        if (this !== peer.pc || !peer.hadPicture) return;
        if (this.connectionState === 'connected') interrupted = false;
        else if (!interrupted && ['disconnected', 'failed'].includes(this.connectionState)) {
          interrupted = true;
          health.interruptions++;
          note('interruption');
        }
      });
    }
    return channel;
  };

  document.addEventListener('DOMContentLoaded', () => {
    const video = document.getElementById('screen');
    const stage = document.getElementById('stage');
    const connection = document.getElementById('connection');
    if (!video || !stage || !connection || !video.requestVideoFrameCallback) return;

    let session, callback, lastFrame = 0, lastInput = 0, retryAt = 0, step = 0;
    let nextAck = 0, probeInput = 0, presented, baseline;
    // Keep the viewer's element as the audio source and coordinate reference.
    // Only the temporary canvas and its worker belong to the recovery path.
    let display = video, pending, source, generation = 0;
    let quietSample, nextSample = 0;
    function removeLayer(layer) {
      if (!layer || layer === video) return;
      layer.observer.disconnect();
      clearTimeout(layer.timeout);
      if (layer.receiver && layer.receiver.transform === layer.transform) {
        try { layer.receiver.transform = null; } catch { /* Receiver already closed. */ }
      }
      layer.worker?.terminate();
      layer.remove();
    }
    function cancelFrame() {
      if (callback != null) display.cancelVideoFrameCallback(callback);
      callback = null;
    }
    function frameShown() {
      quietSample = null;
      lastFrame = performance.now();
      step = 0;
      session.hadPicture = true;
    }
    // A cloned MediaStreamTrack still depends on WebKit releasing decoded
    // frames. For H.264, decode locally from the receiver's assembled frames
    // instead. Always forward the original frame to the viewer unchanged.
    function drawFrames() {
      let canvas, ctx;
      function paint(frame) {
        try {
          if (canvas.width !== frame.displayWidth) canvas.width = frame.displayWidth;
          if (canvas.height !== frame.displayHeight) canvas.height = frame.displayHeight;
          ctx.drawImage(frame, 0, 0);
          self.postMessage(true);
        } finally {
          frame.close();
        }
      }
      const fail = () => self.postMessage(false);
      self.onrtctransform = async ({transformer}) => {
        const reader = transformer.readable.getReader();
        const writer = transformer.writable.getWriter();
        let decoder;
        try {
          canvas = transformer.options.canvas;
          ctx = canvas.getContext('2d', {alpha:false});
          decoder = new VideoDecoder({output:paint, error:fail});
          decoder.configure({codec:'avc1.640033', optimizeForLatency:true});
          let waiting = true;
          transformer.sendKeyFrameRequest?.().catch(() => {});
          self.postMessage('key');
          for (;;) {
            const {value, done} = await reader.read();
            if (done) break;
            try {
              if (value.type === 'key') waiting = false;
              if (!waiting && decoder.state === 'configured') {
                decoder.decode(new EncodedVideoChunk({
                  type:value.type, timestamp:Math.round(performance.now()*1000), data:value.data
                }));
              }
            } finally {
              await writer.write(value);
            }
          }
        } catch { fail(); }
        finally { if (decoder?.state === 'configured') decoder.close(); }
      };
      // Other codecs and older engines use the decoded track when available.
      self.onmessage = async ({data}) => {
        try {
          canvas = data.canvas;
          ctx = canvas.getContext('2d', {alpha:false});
          const processor = new MediaStreamTrackProcessor({track:data.track, maxBufferSize:1});
          const reader = processor.readable.getReader();
          for (;;) {
            const {value, done} = await reader.read();
            if (done) break;
            paint(value);
          }
        } catch { /* Return to the original viewer. */ }
        fail();
      };
    }
    let unsupported = false;
    function refreshDisplay(current) {
      if (unsupported || pending || !window.Worker || !source || source.readyState === 'ended') return;
      const layer = document.createElement('canvas');
      if (!layer.transferControlToOffscreen || !source.clone) return;
      const track = source;
      layer.setAttribute('aria-hidden', 'true');
      const align = () => {
        layer.style.width = video.style.width || '100%';
        layer.style.height = video.style.height || '100%';
        layer.style.transform = video.style.transform;
        layer.style.transition = video.classList.contains('kb-pan')
          ? 'transform 0.2s cubic-bezier(0.22,1,0.36,1)' : '';
      };
      layer.style.cssText = 'position:absolute;left:0;top:0;transform-origin:0 0;object-fit:contain;pointer-events:none;opacity:0';
      layer.observer = new MutationObserver(align);
      layer.observer.observe(video, {attributes:true, attributeFilter:['style','class']});
      align();
      pending = layer;
      const discard = () => {
        if (pending === layer) pending = null;
        else if (display === layer) display = video;
        else return;
        removeLayer(layer);
      };
      const failed = () => {
        if (pending !== layer && display !== layer) return;
        unsupported = true;
        discard();
        note('fallback');
      };
      layer.timeout = setTimeout(discard, 3000);
      display.after(layer);
      let url, clone;
      try {
        url = URL.createObjectURL(new Blob(['(' + drawFrames.toString() + ')()'], {type:'text/javascript'}));
        const worker = layer.worker = new Worker(url);
        worker.onerror = failed;
        worker.onmessage = ({data:painted}) => {
          if (painted === 'key') {
            if (pending === layer) signal(current.channel, 'request-keyframe');
            return;
          }
          if (!painted) return failed();
          if (display === layer) return frameShown();
          if (pending !== layer || session !== current || document.hidden || !connection.hidden ||
              video.srcObject?.getVideoTracks()[0] !== track || current.pc.connectionState !== 'connected') {
            discard();
            return;
          }
          clearTimeout(layer.timeout);
          pending = null;
          cancelFrame();
          const old = display;
          display = layer;
          layer.style.opacity = '1';
          removeLayer(old);
          presented = undefined;
          frameShown();
          health.swaps++;
          note(layer.receiver ? 'independent' : 'display');
        };
        const canvas = layer.transferControlToOffscreen();
        const receiver = current.pc.getReceivers().find(r => r.track === track);
        if (current.h264 && window.RTCRtpScriptTransform && window.VideoDecoder &&
            receiver && (!receiver.transform || receiver.transform === display.transform)) {
          layer.receiver = receiver;
          layer.transform = new RTCRtpScriptTransform(worker, {canvas}, [canvas]);
          receiver.transform = layer.transform;
        } else {
          clone = track.clone();
          worker.postMessage({canvas, track:clone}, [canvas, clone]);
        }
        signal(current.channel, 'request-keyframe');
      } catch {
        clone?.stop();
        failed();
      } finally {
        if (url) URL.revokeObjectURL(url);
      }
    }

    // Distinguish sender silence from decoder trouble without logging user data.
    async function sample(pc) {
      try {
        const stats = await pc.getStats();
        for (const r of stats.values()) {
          if (r.type === 'inbound-rtp' && (r.kind || r.mediaType) === 'video') {
            const codec = stats.get?.(r.codecId)?.mimeType;
            if (session?.pc === pc && !session.reportedCodec && codec) {
              session.reportedCodec = true;
              session.h264 = /h264/i.test(codec);
              note(/h264/i.test(codec) ? 'h264' : /hevc|h265/i.test(codec) ? 'hevc' : 'other-codec');
            }
            return {packets: r.packetsReceived, decoded: r.framesDecoded, lost: r.packetsLost};
          }
        }
      } catch { /* Stats are optional and must never block playback. */ }
    }

    async function diagnose(current, before, after, token, passive = false) {
      const [a, b] = await Promise.all([before, after]);
      if (session !== current || token !== generation || document.hidden) return;
      if (passive ? quietSample !== after : !step) return;
      if (passive && !(b?.decoded > a?.decoded)) return;
      if (!a || !b) note('freeze');
      else if (b.decoded > a.decoded) {
        note('decoded');
        refreshDisplay(current);
      } else if (b.lost > a.lost) note('loss');
      else if (b.packets > a.packets) note('decode-stall');
      else note('quiet');
    }
    function signal(channel, message) {
      if (channel.readyState !== 'open' || channel.bufferedAmount > 0) return;
      try { channel.send(message); } catch { /* Peer closed between checks. */ }
    }
    const activity = () => { lastInput = performance.now(); };
    for (const type of ['touchstart', 'touchmove', 'mousemove', 'mousedown', 'wheel', 'keydown', 'input']) {
      document.addEventListener(type, activity, {capture: true, passive: true});
    }

    function reset() {
      generation++;
      cancelFrame();
      removeLayer(pending);
      removeLayer(display);
      display = video;
      pending = session = source = quietSample = null;
      nextSample = 0;
      step = lastInput = 0;
      presented = undefined;
    }
    document.addEventListener('visibilitychange', reset);
    window.addEventListener('pagehide', reset);

    // Sample presentation once per tick. A healthy data channel, advancing
    // media clock or changing cursor alone doesn't prove a frame was shown.
    setInterval(() => {
      const stream = video.srcObject;
      const track = stream?.getVideoTracks()[0];
      const current = track && peer?.pc.getReceivers().some(r => r.track?.id === track.id) ? peer : null;
      if (!current || document.hidden || !connection.hidden ||
          current.pc.connectionState !== 'connected') {
        reset();
        return;
      }
      const now = performance.now();
      if (session !== current || source?.id !== track.id) {
        reset();
        session = current;
        source = track;
        lastFrame = now;
        // The first frame may already be showing before this timer runs.
        if (video.videoWidth && video.readyState >= 2) current.hadPicture = true;
        nextAck = now + 2500;
      }
      // TailRTC expires a session after 7.5 s without input or receiver
      // feedback. Repeat its idempotent picture acknowledgement even if the
      // desktop is static. Never queue heartbeats behind real user input.
      if (current.hadPicture && now >= nextAck) {
        signal(current.channel, 'video-ready');
        nextAck = now + 2500;
        if (!current.reportedCodec) sample(current.pc);
      }
      // WebKit can stop delivering a pending frame callback while continuing
      // to render. Count only frames that were not dropped, never clock time.
      const quality = display.getVideoPlaybackQuality?.();
      if (quality) {
        const count = quality.totalVideoFrames - quality.droppedVideoFrames;
        if (!display.paused && count > (presented ?? 0)) frameShown();
        presented = count;
      }
      if (display === video && callback == null) {
        const target = display;
        callback = target.requestVideoFrameCallback(() => {
          if (target !== display || current !== session) return;
          callback = null;
          if (!target.paused) frameShown();
        });
      }
      if (step ? now < retryAt : now - lastFrame < 750) return;
      if (!step) {
        // ScreenCaptureKit can legitimately go quiet on an idle desktop.
        if (!display.paused && lastInput <= lastFrame) {
          // Passive viewing should recover too. Sample only after presentation
          // stops, and never wake a static desktop unless decoding advances.
          if (now >= nextSample && !pending) {
            const before = quietSample;
            quietSample = sample(current.pc);
            nextSample = now + 1000;
            if (before) diagnose(current, before, quietSample, generation, true);
          }
          return;
        }
        quietSample = null;
        probeInput = lastInput;
        generation++;
        baseline = sample(current.pc);
        step = 1;
        retryAt = now + 750;
      } else {
        const idle = !display.paused && !track.muted && lastInput <= probeInput;
        // Even one keystroke can change the desktop. Check the decoder after
        // the first probe, but don't keep sending requests for a static Mac.
        if (idle && step === 2) {
          lastInput = step = 0;
          return;
        }
        if (!idle && step === 1) health.repairs++;
        const after = sample(current.pc);
        diagnose(current, baseline, after, generation);
        baseline = after;
        cancelFrame();
        step = 2;
        probeInput = lastInput;
        retryAt = now + 3000;
        if (idle) return;
      }
      signal(current.channel, 'request-keyframe');
      if (display.paused) display.play().catch(() => {});
    }, 250);
  }, {once: true});
})();
