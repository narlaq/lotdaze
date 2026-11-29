// Photos are shrunk and re-encoded ON THE PHONE before upload. Drawing the picture onto a canvas and
// saving a new file keeps only the pixels — the GPS location, camera details and timestamps a phone
// stores inside a photo (EXIF) are left behind. For this scene that matters: a photo taken at the lot
// would otherwise carry the spot's coordinates.

/** Fit (w, h) inside a square of `max` pixels, never enlarging. */
export function fitWithin(w: number, h: number, max: number): { width: number; height: number } {
  const scale = Math.min(1, max / Math.max(w, h))
  return { width: Math.max(1, Math.round(w * scale)), height: Math.max(1, Math.round(h * scale)) }
}

export type PreparedImage = { blob: Blob; ext: 'webp' | 'jpg'; contentType: 'image/webp' | 'image/jpeg'; width: number; height: number }

/**
 * Resize to at most `maxSide` px and re-encode (WebP, or JPEG where the browser can't make WebP).
 * `square` crops to the centre square first (for profile pictures).
 */
export async function prepareImage(file: File, maxSide: number, square = false): Promise<PreparedImage> {
  if (!file.type.startsWith('image/')) throw new Error('Pick a photo (JPG, PNG, HEIC…)')
  // imageOrientation: 'from-image' keeps phone photos upright even though EXIF is dropped.
  const bmp = await createImageBitmap(file, { imageOrientation: 'from-image' }).catch(() => {
    throw new Error('Couldn’t read that photo — try a JPG or PNG')
  })
  const side = Math.min(bmp.width, bmp.height)
  const src = square
    ? { x: (bmp.width - side) / 2, y: (bmp.height - side) / 2, w: side, h: side }
    : { x: 0, y: 0, w: bmp.width, h: bmp.height }
  const { width, height } = fitWithin(src.w, src.h, maxSide)

  const canvas = document.createElement('canvas')
  canvas.width = width
  canvas.height = height
  const ctx = canvas.getContext('2d')
  if (!ctx) throw new Error('This browser can’t process photos')
  ctx.drawImage(bmp, src.x, src.y, src.w, src.h, 0, 0, width, height)
  bmp.close()

  const toBlob = (type: string, q: number) => new Promise<Blob | null>((ok) => canvas.toBlob(ok, type, q))
  const webp = await toBlob('image/webp', 0.82)
  if (webp && webp.type === 'image/webp') return { blob: webp, ext: 'webp', contentType: 'image/webp', width, height }
  const jpg = await toBlob('image/jpeg', 0.85)        // older Safari can't encode WebP
  if (!jpg) throw new Error('Couldn’t save that photo')
  return { blob: jpg, ext: 'jpg', contentType: 'image/jpeg', width, height }
}
