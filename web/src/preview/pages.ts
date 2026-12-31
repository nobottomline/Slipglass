// Stand-in screenshots and scans, drawn here so the preview ships no real documents.
type Draw = (ctx: CanvasRenderingContext2D, width: number, height: number) => void

function jpeg(width: number, height: number, draw: Draw) {
  const canvas = document.createElement('canvas')
  canvas.width = width
  canvas.height = height
  const ctx = canvas.getContext('2d')!
  ctx.fillStyle = '#fff'
  ctx.fillRect(0, 0, width, height)
  draw(ctx, width, height)
  return canvas.toDataURL('image/jpeg', 0.86).split(',')[1]
}

function lines(ctx: CanvasRenderingContext2D, x: number, y: number, widths: number[], gap: number, weight: number) {
  ctx.fillStyle = '#c3c9c7'
  widths.forEach((width, i) => ctx.fillRect(x, y + i * gap, width, weight))
}

export const problemPage = (number: number, formula: string) => jpeg(300, 200, ctx => {
  ctx.fillStyle = '#20302d'
  ctx.font = '600 17px -apple-system, sans-serif'
  ctx.fillText(`Problem ${number}`, 22, 36)
  ctx.font = 'italic 24px "Times New Roman", serif'
  ctx.fillText(formula, 22, 78)
  lines(ctx, 22, 104, [250, 232, 256, 180], 17, 6)
})

export const circuitPage = () => jpeg(300, 200, ctx => {
  ctx.strokeStyle = '#20302d'
  ctx.lineWidth = 2.5
  ctx.strokeRect(58, 62, 184, 92)
  ctx.fillStyle = '#fff'
  ctx.fillRect(120, 50, 60, 24)
  ctx.strokeRect(120, 50, 60, 24)
  ctx.fillRect(46, 92, 24, 32)
  ctx.beginPath()
  ctx.arc(58, 108, 15, 0, Math.PI * 2)
  ctx.stroke()
  ctx.fillStyle = '#20302d'
  ctx.font = '600 14px -apple-system, sans-serif'
  ctx.fillText('R = 47 Ω', 118, 38)
  ctx.fillText('12 V', 12, 82)
})

// A little skew and grain, the way a phone photo of a handout looks.
export const scoringScan = () => jpeg(1100, 1420, (ctx, width, height) => {
  ctx.fillStyle = '#fbfaf6'
  ctx.fillRect(0, 0, width, height)
  ctx.save()
  ctx.rotate(-0.006)
  ctx.fillStyle = '#1d2422'
  ctx.font = '600 54px "Times New Roman", serif'
  ctx.fillText('Kestrel score', 110, 180)
  ctx.font = '36px "Times New Roman", serif'
  ctx.fillText('Revised rule, second edition', 110, 244)
  const text = [
    'Each entry reports two measurements, x and y. The revised rule replaces',
    'the table on page 1 and applies to every entry scored after the change.',
  ]
  ctx.font = '29px "Times New Roman", serif'
  text.forEach((line, i) => ctx.fillText(line, 110, 340 + i * 44))
  ctx.strokeStyle = '#1d2422'
  ctx.lineWidth = 2
  ctx.strokeRect(110, 450, 880, 150)
  ctx.font = 'italic 58px "Times New Roman", serif'
  ctx.fillText('K = 7x − 2y + 13', 330, 545)
  ctx.font = '29px "Times New Roman", serif'
  const rest = [
    'Worked example. For x = 3 and y = 1 the score is',
    '7 · 3 − 2 · 1 + 13 = 32.',
    '',
    'A negative score is recorded as zero. Do not round the measurements',
    'before substituting them. Round only the final score, half up.',
    '',
    'Entries with a missing y are returned to the scorer. They never receive',
    'a provisional score under the revised rule.',
  ]
  rest.forEach((line, i) => ctx.fillText(line, 110, 690 + i * 46))
  ctx.textAlign = 'center'
  ctx.fillText('2', width / 2, 1320)
  ctx.restore()
  for (let i = 0; i < 5200; i++) {
    ctx.fillStyle = `rgba(60, 55, 40, ${0.03 + ((i * 37) % 11) / 160})`
    ctx.fillRect((i * 7919) % width, (i * 6101) % height, 2, 2)
  }
})
