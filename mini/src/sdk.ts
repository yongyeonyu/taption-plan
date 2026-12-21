// 앱인토스 SDK를 부르는 자리는 이 파일 하나다. 세션 교환에서 동시 인증 요청을 합친다.
import { User, saveBase64Data } from '@apps-in-toss/web-framework';

export type AnonCode = { ok: true; code: string } | { ok: false; reason: 'update_app' | 'unavailable' };

/** 앱인토스 SDK 3.6.0+. 서버에서 한 번만 교환하는 인증 코드를 발급한다. */
export async function anonymousAuthCode(): Promise<AnonCode> {
  try {
    const found = await User.createAnonymousKeyAuthCode();
    return typeof found?.code === 'string' && found.code &&
      typeof found.expiresIn === 'number' && Number.isFinite(found.expiresIn) && found.expiresIn > 0
      ? { ok: true, code: found.code } : { ok: false, reason: 'unavailable' };
  } catch (error) {
    const code = (error as { code?: string } | null)?.code;
    return { ok: false, reason: code === 'UNSUPPORTED_APP_VERSION' || code === 'UNSUPPORTED_OS_VERSION' ? 'update_app' : 'unavailable' };
  }
}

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
