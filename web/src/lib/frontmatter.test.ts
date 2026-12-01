import { describe, expect, it } from 'vitest'
import { parseFrontMatter } from './frontmatter'

const doc = `---
workId: dragons-lair
title: Dragon's Lair
year: 1983
confidence: high
sources:
  - label: Dragon's Lair Project – Dragon's Lair
    url: https://www.dragons-lair-project.com/games/pages/dl.asp
  - label: "Second: source"
    url: https://example.com/x
---
## Overview
Hello.
`

describe('parseFrontMatter', () => {
  it('parses scalars, sources and body', () => {
    const { meta, body } = parseFrontMatter(doc)
    expect(meta.workId).toBe('dragons-lair')
    expect(meta.year).toBe('1983')
    expect(meta.sources).toHaveLength(2)
    expect(meta.sources[0].url).toBe('https://www.dragons-lair-project.com/games/pages/dl.asp')
    expect(meta.sources[1].label).toBe('Second: source')
    expect(body.startsWith('## Overview')).toBe(true)
  })
  it('handles CRLF and missing front matter', () => {
    expect(parseFrontMatter(doc.replace(/\n/g, '\r\n')).meta.sources).toHaveLength(2)
    const r = parseFrontMatter('# just markdown')
    expect(r.meta.sources).toEqual([])
    expect(r.body).toBe('# just markdown')
  })
})
