// Simple cart using localStorage
const CART_KEY = 'grocery_cart_v1'

function loadCart() {
  try {
    return JSON.parse(localStorage.getItem(CART_KEY) || '[]')
  } catch(e) {
    return []
  }
}

function saveCart(cart) {
  localStorage.setItem(CART_KEY, JSON.stringify(cart))
  renderCart()
}

function addToCart(item) {
  const cart = loadCart()
  const idx = cart.findIndex(c => c.id == item.id)
  if (idx >= 0) cart[idx].qty += 1
  else cart.push({...item, qty:1})
  saveCart(cart)
}

function renderCart() {
  const el = document.getElementById('cart-contents')
  if (!el) return
  const cart = loadCart()
  if (cart.length === 0) {
    el.innerHTML = '<p class="text-muted">Your cart is empty</p>'
    return
  }
  let html = '<ul class="mb-0">'
  let total = 0
  cart.forEach(c => {
    total += c.price * c.qty
    html += `<li class="d-flex justify-content-between align-items-center py-2">
      <div><strong>${c.name}</strong> <small class="text-muted">x${c.qty}</small></div>
      <div>$${(c.price * c.qty).toFixed(2)}</div>
    </li>`
  })
  html += `</ul><hr><div class="d-flex justify-content-between"><strong>Total</strong><strong>$${total.toFixed(2)}</strong></div>`
  el.innerHTML = html
}

document.addEventListener('DOMContentLoaded', () => {
  renderCart()
  document.querySelectorAll('.add-to-cart').forEach(btn => {
    btn.addEventListener('click', (e) => {
      const id = btn.dataset.id
      const name = btn.dataset.name
      const price = parseFloat(btn.dataset.price)
      addToCart({id, name, price})
      // tiny feedback
      btn.classList.remove('btn-outline-primary')
      btn.classList.add('btn-success')
      setTimeout(()=>{ btn.classList.add('btn-outline-primary'); btn.classList.remove('btn-success') }, 600)
    })
  })

  const checkoutBtn = document.getElementById('checkout-btn')
  if (checkoutBtn) {
    checkoutBtn.addEventListener('click', async () => {
      const cart = loadCart()
      if (cart.length === 0) { alert('Cart empty'); return }
      // send to server for processing
      try {
        const resp = await fetch('/checkout', {
          method: 'POST',
          headers: {'Content-Type':'application/json'},
          body: JSON.stringify({cart})
        })
        const j = await resp.json()
        if (resp.ok && j.ok) {
          alert('Order successful! Total: $' + j.total.toFixed(2))
          localStorage.removeItem(CART_KEY)
          renderCart()
          window.location.reload()
        } else {
          alert('Checkout failed: ' + (j.msg || 'unknown'))
        }
      } catch (err) {
        alert('Checkout error: ' + err.message)
      }
    })
  }
})