// Runs only in Duo's isolated content world. Keep the viewer's TLS origin,
// cookies and existing WebRTC session when switching desktops.
(() => {
  const bar = document.getElementById('revealBar');
  const toolbar = document.getElementById('toolbar');
  function settings(event) {
    if (!event.isTrusted) return;
    event.stopImmediatePropagation();
    window.webkit.messageHandlers.status.postMessage('settings');
  }
  if (bar) {
    bar.setAttribute('aria-label', 'Computer settings');
    bar.addEventListener('click', settings, true);
  }
  if (toolbar) {
    const gear = document.createElement('button');
    gear.type = 'button';
    gear.setAttribute('aria-label', 'Computer settings');
    gear.textContent = '⚙︎';
    gear.style.fontSize = '20px';
    gear.addEventListener('click', settings);
    toolbar.prepend(gear);
    window.duoToolbarSettings = visible => {
      gear.style.display = visible ? '' : 'none';
      if (bar) bar.style.display = visible ? '' : 'none';
    };
  }

  async function api(path, body) {
    const response = await fetch(path, {
      mode: 'same-origin', cache: 'no-store',
      ...(body && {method: 'POST', headers: {'Content-Type': 'application/json'}, body: JSON.stringify(body)})
    });
    const data = await response.json();
    if (!response.ok) throw Error(data.error || 'The Mac declined the display change.');
    return data;
  }

  window.duoDisplay = async ({action, id, mode}) => {
    try {
      if (action === 'toolbar') {
        bar.click();
        return '{}';
      }
      const host = await api('/api/status');
      if (host.platform !== 'macos') throw Error('Display settings require a Mac host.');
      const displays = host.displays;
      if (action === 'status') {
        return JSON.stringify({displays, current: decodeURIComponent(location.pathname.split('/')[2] || ''),
          virtual: host.virtualDisplays !== false});
      }
      let next = displays.find(d => d.id === id);
      if (action === 'match') {
        const virtual = displays.find(d => d.isVirtual);
        if ((virtual?.id || '') !== id) throw Error('Displays changed. Refresh and try again.');
        next = await api(virtual ? '/api/displays/virtual/mode' : '/api/displays', mode);
        if (next.width !== mode.width || next.height !== mode.height)
          throw Error('The Mac could not apply this size.');
      } else if (!next) throw Error('This display is no longer available.');
      else if (action === 'mode' || action === 'restore') {
        next = await api('/api/displays/' + encodeURIComponent(id) + '/mode',
          action === 'restore' ? {restore: true} : mode);
      } else if (action !== 'select') throw Error('Unknown display action.');
      history.replaceState(null, '', '/display/' + encodeURIComponent(next.id));
      window.dispatchEvent(new PopStateEvent('popstate'));
      return '{}';
    } catch (error) {
      return JSON.stringify({error: error.message});
    }
  };
})();
