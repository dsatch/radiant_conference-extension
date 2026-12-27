// The registration form: keeps the full conference and its days in step,
// shows a partner's choices to a couple, and adds up the total. The form
// works without it; the site checks the choices and prices again.
const dollars = (amount) => `$${amount.toLocaleString("en")}`

for (const form of document.querySelectorAll("form[data-conference]")) {
  const list = form.querySelector("#conference_options")
  const holder = list.querySelector("li[data-level='0']")
  const items = (level) => [...list.querySelectorAll(`li[data-level='${level}']`)]
  const box = (item) => item.querySelector(":scope > input[type=checkbox]")
  const days = items(1)
  const couple = () => form.querySelector("input[name$='[single_or_couple]']:checked")?.value === "couple"

  // Every day is the full conference, and the full conference is every day.
  const inStep = () => {
    if (!days.length) return
    const chosen = days.filter((day) => box(day).checked).length
    box(holder).checked = chosen === days.length
    box(holder).indeterminate = chosen > 0 && chosen < days.length
  }

  const extras = [...list.querySelectorAll("li[data-level]")].filter((item) => Number(item.dataset.level) > 2)
  const whose = (input) => input.classList.contains("partner") ? "partner" : "member"

  const clearOptions = (day) => {
    if (!box(day).checked) day.querySelectorAll("input[type=radio]").forEach((radio) => { radio.checked = false })
    clearExtras()
  }

  // What's ticked below an option goes with it.
  const clearExtras = () => extras.forEach((item) => {
    const option = item.closest("li[data-level='2']")
    item.querySelectorAll(":scope > input").forEach((tick) => {
      if (!option.querySelector(`:scope > input.${whose(tick)}`).checked) tick.checked = false
    })
  })

  const total = () => {
    const each = couple() ? 2 : 1
    const number = (item, name) => Number(item.dataset[name]) || 0
    const ticked = [holder, ...days].filter((item) => box(item).checked)
    const options = [...items(2), ...extras].flatMap((item) =>
      [...item.querySelectorAll(":scope > input:checked")].filter((radio) => couple() || !radio.classList.contains("partner")).map(() => item))
    if (!ticked.length) return 0

    const sum = (some, name) => some.reduce((all, item) => all + number(item, name), 0)
    if (box(holder).checked && number(holder, "price") > 0) {
      return number(holder, "price") * each + sum(ticked, "extraLevy") + sum(options, "extraLevy")
    }
    return number(holder, "dayFee") * each + sum(ticked, "price") * each + sum(ticked, "dayFee") + sum(options, "price")
  }

  const show = () => {
    form.querySelectorAll(".partner").forEach((part) => { part.hidden = !couple() })
    const line = list.querySelector("li.total")
    line.hidden = false
    line.querySelector(".total").textContent = dollars(total())
  }

  form.addEventListener("change", ({ target }) => {
    if (target === box(holder)) days.forEach((day) => { box(day).checked = target.checked; clearOptions(day) })
    const day = days.find((item) => item.contains(target))
    if (day && target.type === "radio") box(day).checked = true
    const extra = extras.find((item) => item.contains(target))
    if (extra && target.checked) {
      extra.closest("li[data-level='2']").querySelector(`:scope > input.${whose(target)}`).checked = true
      box(day).checked = true
    }
    if (day) clearOptions(day)
    inStep()
    show()
  })

  inStep()
  show()
}

document.addEventListener("submit", (event) => {
  const question = event.target.dataset?.conferenceConfirm
  if (question && !window.confirm(question)) event.preventDefault()
})
