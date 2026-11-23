// Pro 원타임 구매 확인(PRO1123A01). 앱이 StoreKit 2에서 받은 서명 거래(JWS)를 서버가 직접 검증한다.
// - 머리글 x5c(잎 → 중간 → 뿌리) 각 인증서의 서명을 다음 인증서 공개 키로 확인하고, 뿌리는 Apple Root CA - G3 지문과 같아야 한다.
// - 잎·중간 인증서에 Apple이 붙이는 표시(OID)가 있어야 하고, 모두 유효 기간 안이어야 한다.
// - JWS(ES256) 서명은 잎 인증서 공개 키로 확인한다. 본문의 앱 묶음 ID·상품 ID·환불 여부를 본다.
// App Store Connect 키가 필요 없다. 거래 원문은 저장하지 않는다.

/** Apple Root CA - G3 (https://www.apple.com/certificateauthority/) DER의 SHA-256. */
export const APPLE_ROOT_G3_SHA256 = "63343abfb89a6a03ebb57e9b3f5fa7be7c4f5c756f3017b3a8c488c3653e9179";
export const PRO_PRODUCT_ID = "com.taption.plan.pro";
export const APP_BUNDLE_ID = "com.taption.plan";
const LEAF_MARKER = "1.2.840.113635.100.6.11.1";
const INTERMEDIATE_MARKER = "1.2.840.113635.100.6.2.1";
const MAX_JWS_BYTES = 16_384;

// MARK: DER

function readTlv(bytes, offset) {
  const tag = bytes[offset];
  let length = bytes[offset + 1], header = 2;
  if (length & 0x80) {
    const count = length & 0x7f;
    if (count < 1 || count > 4) throw new Error("der_length");
    length = 0;
    for (let i = 0; i < count; i++) length = length * 256 + bytes[offset + 2 + i];
    header += count;
  }
  const start = offset + header, end = start + length;
  if (end > bytes.length) throw new Error("der_overflow");
  return { tag, start, end, header, total: header + length, offset };
}

function children(bytes, tlv) {
  const out = [];
  for (let at = tlv.start; at < tlv.end;) {
    const child = readTlv(bytes, at);
    out.push(child);
    at = child.end;
  }
  return out;
}

function oid(bytes, tlv) {
  const body = bytes.subarray(tlv.start, tlv.end);
  const parts = [Math.floor(body[0] / 40), body[0] % 40];
  let value = 0;
  for (let i = 1; i < body.length; i++) {
    value = value * 128 + (body[i] & 0x7f);
    if (!(body[i] & 0x80)) { parts.push(value); value = 0; }
  }
  return parts.join(".");
}

function time(bytes, tlv) {
  const text = new TextDecoder().decode(bytes.subarray(tlv.start, tlv.end));
  const m = tlv.tag === 0x17 ? /^(\d{2})(\d{2})(\d{2})(\d{2})(\d{2})(\d{2})Z$/.exec(text) : /^(\d{4})(\d{2})(\d{2})(\d{2})(\d{2})(\d{2})Z$/.exec(text);
  if (!m) throw new Error("der_time");
  let year = Number(m[1]);
  if (tlv.tag === 0x17) year += year < 50 ? 2000 : 1900;
  return Date.UTC(year, Number(m[2]) - 1, Number(m[3]), Number(m[4]), Number(m[5]), Number(m[6]));
}

const SIG_HASH = { "1.2.840.10045.4.3.2": "SHA-256", "1.2.840.10045.4.3.3": "SHA-384" };
const CURVES = { "1.2.840.10045.3.1.7": ["P-256", 32], "1.3.132.0.34": ["P-384", 48] };

/** 인증서 DER에서 서명 대상(tbs)·서명·공개 키·유효 기간·확장 OID 목록을 꺼낸다. */
export function parseCertificate(der) {
  const top = readTlv(der, 0);
  const [tbs, algorithm, signature] = children(der, top);
  const fields = children(der, tbs);
  let i = fields[0].tag === 0xa0 ? 1 : 0; // [0] 판(version)
  i += 1; // 일련번호
  i += 1; // 서명 방식
  i += 1; // 발급자
  const validity = children(der, fields[i++]);
  i += 1; // 주체
  const spki = fields[i++];
  const spkiAlg = children(der, children(der, spki)[0]);
  const extensions = [];
  for (const field of fields.slice(i)) {
    if (field.tag !== 0xa3) continue;
    for (const ext of children(der, children(der, field)[0])) extensions.push(oid(der, children(der, ext)[0]));
  }
  const sigBits = der.subarray(signature.start + 1, signature.end); // 앞 1바이트는 남는 비트 수
  return {
    tbs: der.subarray(tbs.offset, tbs.end),
    hash: SIG_HASH[oid(der, children(der, algorithm)[0])] ?? null,
    signature: sigBits,
    spki: der.subarray(spki.offset, spki.end),
    curve: CURVES[spkiAlg[1] ? oid(der, spkiAlg[1]) : ""] ?? null,
    notBefore: time(der, validity[0]),
    notAfter: time(der, validity[1]),
    extensions,
  };
}

/** DER ECDSA 서명(SEQUENCE{r, s}) → WebCrypto가 받는 r||s. */
export function derSignatureToRaw(der, size) {
  const seq = readTlv(der, 0);
  const [r, s] = children(der, seq);
  const out = new Uint8Array(size * 2);
  for (const [part, at] of [[r, 0], [s, size]]) {
    let value = der.subarray(part.start, part.end);
    while (value.length > size && value[0] === 0) value = value.subarray(1);
    if (value.length > size) throw new Error("der_signature");
    out.set(value, at + size - value.length);
  }
  return out;
}

// MARK: 검증

const b64urlBytes = (text) => Uint8Array.from(atob(text.replace(/-/g, "+").replace(/_/g, "/") + "=".repeat((4 - (text.length % 4)) % 4)), (c) => c.charCodeAt(0));
const b64Bytes = (text) => Uint8Array.from(atob(text), (c) => c.charCodeAt(0));
const hex = (buffer) => [...new Uint8Array(buffer)].map((b) => b.toString(16).padStart(2, "0")).join("");

async function publicKey(cert) {
  if (!cert.curve) throw new Error("bad_curve");
  return crypto.subtle.importKey("spki", cert.spki, { name: "ECDSA", namedCurve: cert.curve[0] }, false, ["verify"]);
}

async function signedBy(child, parent) {
  if (!child.hash || !parent.curve) return false;
  const raw = derSignatureToRaw(child.signature, parent.curve[1]);
  return crypto.subtle.verify({ name: "ECDSA", hash: child.hash }, await publicKey(parent), raw, child.tbs);
}

/**
 * 서명 거래 JWS를 검증하고 본문을 돌려준다. { ok: true, transaction } 또는 { ok: false, error }.
 * rootSha256은 시험에서만 바꾼다.
 */
export async function verifySignedTransaction(jws, { now = Date.now(), rootSha256 = APPLE_ROOT_G3_SHA256 } = {}) {
  if (typeof jws !== "string" || jws.length > MAX_JWS_BYTES) return { ok: false, error: "bad_jws" };
  const parts = jws.split(".");
  if (parts.length !== 3) return { ok: false, error: "bad_jws" };
  try {
    const header = JSON.parse(new TextDecoder().decode(b64urlBytes(parts[0])));
    if (header?.alg !== "ES256" || !Array.isArray(header.x5c) || header.x5c.length !== 3) return { ok: false, error: "bad_header" };
    const ders = header.x5c.map((c) => b64Bytes(String(c)));
    if (hex(await crypto.subtle.digest("SHA-256", ders[2])) !== rootSha256) return { ok: false, error: "untrusted_root" };
    const [leaf, intermediate, root] = ders.map(parseCertificate);
    for (const cert of [leaf, intermediate, root]) if (now < cert.notBefore || now > cert.notAfter) return { ok: false, error: "cert_expired" };
    if (!leaf.extensions.includes(LEAF_MARKER) || !intermediate.extensions.includes(INTERMEDIATE_MARKER)) return { ok: false, error: "not_apple_cert" };
    if (!(await signedBy(leaf, intermediate)) || !(await signedBy(intermediate, root))) return { ok: false, error: "bad_chain" };
    if (leaf.curve?.[0] !== "P-256") return { ok: false, error: "bad_curve" };
    const signature = b64urlBytes(parts[2]);
    if (signature.length !== 64) return { ok: false, error: "bad_signature" };
    const valid = await crypto.subtle.verify({ name: "ECDSA", hash: "SHA-256" }, await publicKey(leaf), signature, new TextEncoder().encode(`${parts[0]}.${parts[1]}`));
    if (!valid) return { ok: false, error: "bad_signature" };
    const transaction = JSON.parse(new TextDecoder().decode(b64urlBytes(parts[1])));
    return { ok: true, transaction };
  } catch {
    return { ok: false, error: "bad_jws" };
  }
}

/** 검증된 거래가 이 앱의 Pro 원타임 구매인지. */
export function grantsPro(transaction, { bundleId = APP_BUNDLE_ID, productId = PRO_PRODUCT_ID } = {}) {
  return transaction?.bundleId === bundleId && transaction?.productId === productId
    && transaction?.type === "Non-Consumable" && !transaction?.revocationDate;
}
