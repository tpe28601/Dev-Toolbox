// 無損重壓 PNG：瀏覽器截圖為了快，壓縮率偏低。去掉全不透明的 alpha，再逐列挑最好壓的 filter。
import { deflateSync, inflateSync, crc32 } from 'node:zlib'

function paeth(a, b, c) {
  const p = a + b - c
  const pa = Math.abs(p - a), pb = Math.abs(p - b), pc = Math.abs(p - c)
  return pa <= pb && pa <= pc ? a : pb <= pc ? b : c
}
const predict = (type, a, b, c) => [0, a, b, (a + b) >> 1, type === 4 ? paeth(a, b, c) : 0][type]

function decode(file) {
  let width, height, channels
  const data = []
  for (let at = 8; at < file.length;) {
    const size = file.readUInt32BE(at)
    const type = file.toString('latin1', at + 4, at + 8)
    const body = file.subarray(at + 8, at + 8 + size)
    if (type === 'IHDR') {
      width = body.readUInt32BE(0)
      height = body.readUInt32BE(4)
      channels = { 2: 3, 6: 4 }[body[9]]
      if (body[8] !== 8 || !channels || body[12]) throw new Error('只支援 8 位元、非交錯的 RGB／RGBA PNG。')
    } else if (type === 'IDAT') data.push(body)
    at += size + 12
  }
  const raw = inflateSync(Buffer.concat(data))
  const stride = width * channels
  const pixels = Buffer.alloc(stride * height)
  for (let y = 0; y < height; y++) {
    const type = raw[y * (stride + 1)]
    for (let x = 0; x < stride; x++) {
      const at = y * stride + x
      const a = x >= channels ? pixels[at - channels] : 0
      const b = y ? pixels[at - stride] : 0
      const c = y && x >= channels ? pixels[at - stride - channels] : 0
      pixels[at] = raw[y * (stride + 1) + 1 + x] + predict(type, a, b, c)
    }
  }
  return { width, height, channels, pixels }
}

function chunk(type, body) {
  const out = Buffer.alloc(body.length + 12)
  out.writeUInt32BE(body.length, 0)
  out.write(type, 4, 'latin1')
  body.copy(out, 8)
  out.writeUInt32BE(crc32(out.subarray(4, body.length + 8)), body.length + 8)
  return out
}

// limit：無損壓完還超過時，把每個色版捨去最低位元（肉眼看不出差別）再壓一次
export function recompress(file, limit = Infinity) {
  const best = encode(file, 0xff)
  return best.length > limit ? encode(file, 0xfe) : best
}

function encode(file, mask) {
  const { width, height, channels, pixels } = decode(file)
  const rgb = Buffer.alloc(width * height * 3)
  for (let i = 0; i < width * height; i++) {
    if (channels === 4 && pixels[i * 4 + 3] !== 255) return file // 有透明就不動
    for (let k = 0; k < 3; k++) {
      const v = pixels[i * channels + k]
      rgb[i * 3 + k] = v === 255 ? v : v & mask
    }
  }
  const stride = width * 3
  const header = Buffer.alloc(13)
  header.writeUInt32BE(width, 0)
  header.writeUInt32BE(height, 4)
  header.set([8, 2, 0, 0, 0], 8)
  const build = (types) => {
    const rows = Buffer.alloc((stride + 1) * height)
    for (let y = 0; y < height; y++) {
      let best = Infinity
      for (const type of types) {
        const line = Buffer.alloc(stride + 1)
        line[0] = type
        let cost = 0
        for (let x = 0; x < stride; x++) {
          const at = y * stride + x
          const a = x >= 3 ? rgb[at - 3] : 0
          const b = y ? rgb[at - stride] : 0
          const c = y && x >= 3 ? rgb[at - stride - 3] : 0
          const v = (rgb[at] - predict(type, a, b, c)) & 255
          line[x + 1] = v
          cost += v < 128 ? v : 256 - v
        }
        if (cost < best) { best = cost; line.copy(rows, y * (stride + 1)) }
      }
    }
    return Buffer.concat([file.subarray(0, 8), chunk('IHDR', header), chunk('IDAT', deflateSync(rows, { level: 9, memLevel: 9 })), chunk('IEND', Buffer.alloc(0))])
  }
  const original = mask === 0xff ? [file] : []
  return [...original, build([0, 1, 2, 3, 4]), build([2]), build([1])].reduce((a, b) => (b.length < a.length ? b : a))
}
