import type { LectureSource } from '../bridge/types'

export const sourceKey = (source: LectureSource) => source.document + ':' + source.page

const MARK = /\[D\d+:\d+\]/

// Bind only the references that the host has independently observed.
export function bindCitations(
  tree: DocumentFragment,
  { sources, running, courseOnly }: { sources: LectureSource[]; running: boolean; courseOnly: boolean },
) {
  for (const link of tree.querySelectorAll('a')) {
    if (courseOnly || MARK.test(link.textContent ?? '')) link.replaceWith(...link.childNodes)
  }
  tree.normalize()
  const walker = document.createTreeWalker(tree, NodeFilter.SHOW_TEXT)
  const nodes: Text[] = []
  while (walker.nextNode()) {
    const node = walker.currentNode as Text
    if (!node.parentElement?.closest('a,code,pre,.katex,.plot-card') && MARK.test(node.data)) nodes.push(node)
  }
  for (const node of nodes) {
    node.replaceWith(...node.data.split(/(\[D\d+:\d+\])/).map((part, i) => {
      if (i % 2 === 0) return part
      const found = sources.findIndex(source => sourceKey(source) === part.slice(1, -1))
      if (found < 0) return running ? part : '(page unverified)'
      const source = sources[found]
      const button = document.createElement('button')
      button.type = 'button'
      button.className = 'cite'
      button.textContent = String(found + 1)
      button.setAttribute('aria-label', `Open source ${found + 1}: ${source.title}, page ${source.page}`)
      button.dataset.source = String(found)
      return button
    }))
  }
}
