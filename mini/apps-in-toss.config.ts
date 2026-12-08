import { defineConfig } from '@apps-in-toss/web-framework/config';

// appName은 콘솔 등록값과 완전히 같아야 한다(한 번 등록하면 바꿀 수 없다). 등록값은 대표가 확인한다(TOS1208A01 P1).
export default defineConfig({
  appName: 'bokki-plan',
  webView: {
    pullToRefreshEnabled: false,
    allowsInlineMediaPlayback: false,
  },
  permissions: [], // 지금 쓰는 권한 없음(위치·사진·연락처를 읽지 않는다)
  webBundleDir: 'dist',
});
