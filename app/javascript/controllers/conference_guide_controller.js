import { Controller } from "@hotwired/stimulus"

// The conference's guided setup: rows to add, take away and put in order,
// and readers and pages found as they're typed.
export default class extends Controller {
  static targets = ["rows", "blank"]
  static values = { pages: String, readers: String }

  connect() {
    this.made = 0
  }

  disconnect() {
    clearTimeout(this.timer)
  }

  add() {
    const holder = document.createElement("div")
    holder.innerHTML = this.blankTarget.innerHTML.replaceAll("NEW", `new${this.made++}`)
    const row = holder.firstElementChild
    this.rowsTarget.append(row)
    row.querySelector("input:not([type=hidden])").focus()
  }

  row(event) { return event.currentTarget.closest("fieldset") }

  remove(event) {
    this.row(event).remove()
  }

  up(event) {
    const row = this.row(event)
    row.previousElementSibling?.before(row)
    event.currentTarget.focus()
  }

  down(event) {
    const row = this.row(event)
    row.nextElementSibling?.after(row)
    event.currentTarget.focus()
  }

  findPages(event) { this.find(event.target, this.pagesValue) }
  findReaders(event) { this.find(event.target, this.readersValue) }

  find(box, address) {
    clearTimeout(this.timer)
    this.timer = setTimeout(async () => {
      const response = await fetch(`${address}?q=${encodeURIComponent(box.value)}`, { headers: { Accept: "text/html" } })
      if (response.ok) box.list.innerHTML = await response.text()
    }, 200)
  }
}
