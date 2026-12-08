// 서버 `ai-core.js`와 같은 16자리 ID 규칙(0 O 1 l I 없음).
const ALPHABET = '23456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz';
export function newId(prefix: 'req' | 'exp' | 'trip'): string {
  const limit = 256 - (256 % ALPHABET.length);
  let out = '';
  while (out.length < 16) {
    for (const byte of crypto.getRandomValues(new Uint8Array(24))) {
      if (byte < limit && out.length < 16) out += ALPHABET[byte % ALPHABET.length];
    }
  }
  return `${prefix}_${out}`;
}
