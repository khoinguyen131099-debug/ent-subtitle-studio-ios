// Thông tin chung của app và môi trường chạy.
export const APP_VERSION = '0.2.0';

export function isStandalone() {
  return window.navigator.standalone === true ||
    (window.matchMedia && window.matchMedia('(display-mode: standalone)').matches);
}

export function formatDateTime(ms) {
  if (!ms) return '—';
  return new Date(ms).toLocaleString('vi-VN', { dateStyle: 'short', timeStyle: 'short' });
}

export function daysSince(ms) {
  return Math.floor((Date.now() - ms) / 86400000);
}
