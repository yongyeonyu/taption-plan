// 앱인토스 SDK를 부르는 자리는 이 파일 하나다(브릿지 과호출 금지: 값은 한 번 받아 기억한다).
import { User, saveBase64Data } from '@apps-in-toss/web-framework';

export type AnonKey = { ok: true; hash: string } | { ok: false; reason: 'update_app' | 'unavailable' };

let cached: Promise<AnonKey> | null = null;
/** 익명 키. 로그인 화면·동의 창 없이 조용히 받는다. 실패해도 화면은 뜨고 안내만 한다. */
export function anonKey(): Promise<AnonKey> {
  cached ??= (async (): Promise<AnonKey> => {
    try {
      const found = await User.getAnonymousKey();
      const hash = (found as { hash?: unknown } | undefined)?.hash;
      return typeof hash === 'string' && hash ? { ok: true, hash } : { ok: false, reason: 'unavailable' };
    } catch (error) {
      const code = (error as { code?: string } | null)?.code;
      return { ok: false, reason: code === 'UNSUPPORTED_APP_VERSION' || code === 'UNSUPPORTED_OS_VERSION' ? 'update_app' : 'unavailable' };
    }
  })();
  return cached;
}
export const ANON_MESSAGE: Record<'update_app' | 'unavailable', string> = {
  update_app: '토스 앱을 업데이트하면 AI 일정 만들기를 쓸 수 있어요.',
  unavailable: '지금은 AI 일정 만들기를 쓸 수 없어요. 잠시 뒤 다시 시도해 주세요.',
};

/** CSV를 파일로 내보낸다. 토스 앱 밖(브라우저)에서는 내려받기로 대신한다. */
export async function saveCsv(fileName: string, csv: string): Promise<boolean> {
  const bytes = new TextEncoder().encode(csv);
  let binary = '';
  for (const b of bytes) binary += String.fromCharCode(b);
  try {
    await saveBase64Data({ data: btoa(binary), fileName, mimeType: 'text/csv' });
    return true;
  } catch {
    try {
      const url = URL.createObjectURL(new Blob([csv], { type: 'text/csv' }));
      const a = Object.assign(document.createElement('a'), { href: url, download: fileName });
      a.click();
      URL.revokeObjectURL(url);
      return true;
    } catch { return false; }
  }
}
