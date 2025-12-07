<#
Creates the Grocery-Mart project files (text files only).
Usage:
  - Save this as create_grocery_files.ps1
  - Open PowerShell in the same folder
  - Run: .\create_grocery_files.ps1
Note: This script creates text files. Add an image manually at static/images/placeholder.png if you want.
#>

$ErrorActionPreference = "Stop"

# Create directories
$dirs = @(
  "templates",
  "static",
  "static\css",
  "static\js",
  "static\images"
)
foreach ($d in $dirs) {
  if (-not (Test-Path $d)) {
    New-Item -ItemType Directory -Path $d | Out-Null
    Write-Host "Created directory: $d"
  } else {
    Write-Host "Directory exists: $d"
  }
}

# Helper to write files with UTF8
function Write-File([string]$path, [string]$content) {
  $dir = Split-Path $path -Parent
  if ($dir -and -not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir | Out-Null }
  $content | Out-File -FilePath $path -Encoding utf8 -Force
  Write-Host "Wrote file: $path"
}

# Files content
$readme = @'
# Grocery-Mart

A starter Grocery Mart shopping web app using Flask (Python) and JavaScript, with separate Customer and Cashier roles.

Features
- Customer and Cashier registration/login.
- Cashier-only "Add Item" page to add inventory.
- Product listing with search and client-side cart.
- Beautiful responsive UI using Bootstrap 5.

Quick start (local)
1. Create a virtualenv:
   - python3 -m venv venv
   - source venv/bin/activate
2. Install:
   - pip install -r requirements.txt
3. Initialize DB and run:
   - flask --app app.py db_init
   - flask --app app.py run

Default admin/cashier creation
- Use the register page and choose role "cashier" to create a cashier.

Notes
- Uses SQLite for ease. For production, switch to Postgres and secure secret keys.
- Extend with image uploads, payment integration, and order persistence.
'@

$requirements = @'
Flask==2.3.3
Flask-Login==0.6.3
Flask-SQLAlchemy==3.0.3
Werkzeug==2.3.6
'@

$gitignore = @'
__pycache__/
venv/
.env
*.pyc
'@

$app_py = @'
from flask import Flask, render_template, redirect, url_for, request, flash, session, jsonify
from flask_sqlalchemy import SQLAlchemy
from flask_login import LoginManager, login_user, login_required, logout_user, current_user, UserMixin
from werkzeug.security import generate_password_hash, check_password_hash
from functools import wraps
import os

app = Flask(__name__, static_folder="static", template_folder="templates")
app.config['SECRET_KEY'] = os.environ.get('FM_SECRET', 'dev-secret-key')
app.config['SQLALCHEMY_DATABASE_URI'] = os.environ.get('DATABASE_URL', 'sqlite:///grocery.db')
app.config['SQLALCHEMY_TRACK_MODIFICATIONS'] = False

db = SQLAlchemy(app)
login_manager = LoginManager(app)
login_manager.login_view = 'login'

# Models
class User(db.Model, UserMixin):
    id = db.Column(db.Integer, primary_key=True)
    username = db.Column(db.String(80), unique=True, nullable=False)
    password_hash = db.Column(db.String(200), nullable=False)
    role = db.Column(db.String(20), nullable=False, default='customer')  # 'customer' or 'cashier'
    def set_password(self, pw):
        self.password_hash = generate_password_hash(pw)
    def check_password(self, pw):
        return check_password_hash(self.password_hash, pw)

class Item(db.Model):
    id = db.Column(db.Integer, primary_key=True)
    name = db.Column(db.String(140), nullable=False)
    description = db.Column(db.String(400), default="")
    price = db.Column(db.Float, nullable=False)
    stock = db.Column(db.Integer, default=0)
    image = db.Column(db.String(300), default="/static/images/placeholder.png")

@login_manager.user_loader
def load_user(user_id):
    return User.query.get(int(user_id))

# Role decorator
def roles_required(*roles):
    def decorator(f):
        @wraps(f)
        def wrapped(*args, **kwargs):
            if not current_user.is_authenticated or current_user.role not in roles:
                flash("You do not have access to that page.", "danger")
                return redirect(url_for('index'))
            return f(*args, **kwargs)
        return wrapped
    return decorator

# CLI helper to init DB
@app.cli.command("db_init")
def db_init():
    db.create_all()
    print("Database initialized.")

# Routes
@app.route('/')
def index():
    q = request.args.get('q', '')
    if q:
        items = Item.query.filter(Item.name.ilike(f'%{q}%')).all()
    else:
        items = Item.query.all()
    return render_template('index.html', items=items, q=q)

@app.route('/register', methods=['GET', 'POST'])
def register():
    if request.method == 'POST':
        username = request.form['username'].strip()
        password = request.form['password']
        role = request.form.get('role', 'customer')
        if not username or not password:
            flash("Provide username and password.", "warning")
            return redirect(url_for('register'))
        if User.query.filter_by(username=username).first():
            flash("Username already exists.", "warning")
            return redirect(url_for('register'))
        u = User(username=username, role=role)
        u.set_password(password)
        db.session.add(u)
        db.session.commit()
        flash("Registered. Please log in.", "success")
        return redirect(url_for('login'))
    return render_template('register.html')

@app.route('/login', methods=['GET', 'POST'])
def login():
    if request.method == 'POST':
        username = request.form['username'].strip()
        password = request.form['password']
        user = User.query.filter_by(username=username).first()
        if user and user.check_password(password):
            login_user(user)
            flash("Welcome back, " + user.username, "success")
            if user.role == 'cashier':
                return redirect(url_for('cashier_dashboard'))
            return redirect(url_for('customer_dashboard'))
        flash("Invalid credentials.", "danger")
    return render_template('login.html')

@app.route('/logout')
@login_required
def logout():
    logout_user()
    flash("Logged out.", "info")
    return redirect(url_for('index'))

@app.route('/customer')
@login_required
@roles_required('customer')
def customer_dashboard():
    return render_template('customer_dashboard.html')

@app.route('/cashier')
@login_required
@roles_required('cashier')
def cashier_dashboard():
    items = Item.query.order_by(Item.id.desc()).all()
    return render_template('cashier_dashboard.html', items=items)

# Cashier-only: add item
@app.route('/cashier/add', methods=['GET', 'POST'])
@login_required
@roles_required('cashier')
def add_item():
    if request.method == 'POST':
        name = request.form['name'].strip()
        price = float(request.form['price'])
        stock = int(request.form['stock'])
        description = request.form.get('description','')
        image = request.form.get('image','/static/images/placeholder.png')
        item = Item(name=name, price=price, stock=stock, description=description, image=image)
        db.session.add(item)
        db.session.commit()
        flash("Item added.", "success")
        return redirect(url_for('cashier_dashboard'))
    return render_template('add_item.html')

# API endpoints (JSON)
@app.route('/api/items')
def api_items():
    items = Item.query.all()
    return jsonify([{'id':i.id,'name':i.name,'price':i.price,'stock':i.stock,'description':i.description,'image':i.image} for i in items])

# Minimal checkout (client-side clears cart)
@app.route('/checkout', methods=['POST'])
@login_required
def checkout():
    # For starter: just accept cart payload and return success, real app should persist an Order model
    cart = request.json.get('cart', [])
    # Basic validation
    total = sum([float(item.get('price',0))*int(item.get('qty',1)) for item in cart])
    # Optionally reduce stock (simplified)
    for c in cart:
        item = Item.query.get(int(c.get('id')))
        if item:
            want = int(c.get('qty',1))
            if item.stock >= want:
                item.stock -= want
            else:
                return jsonify({'ok':False, 'msg':f'Not enough stock for {item.name}'}), 400
    db.session.commit()
    return jsonify({'ok':True, 'total':total})

if __name__ == '__main__':
    app.run(debug=True)
'@

$models_py = @'
# (OPTIONAL) You can split models to this file if you prefer modular structure.
from app import db
from werkzeug.security import generate_password_hash, check_password_hash
class User(db.Model):
    id = db.Column(db.Integer, primary_key=True)
    username = db.Column(db.String(80), unique=True, nullable=False)
    password_hash = db.Column(db.String(200), nullable=False)
    role = db.Column(db.String(20), nullable=False, default="customer")
    def set_password(self, pw):
        self.password_hash = generate_password_hash(pw)
    def check_password(self, pw):
        return check_password_hash(self.password_hash, pw)

class Item(db.Model):
    id = db.Column(db.Integer, primary_key=True)
    name = db.Column(db.String(140), nullable=False)
    description = db.Column(db.String(400), default="")
    price = db.Column(db.Float, nullable=False)
    stock = db.Column(db.Integer, default=0)
    image = db.Column(db.String(300), default="/static/images/placeholder.png")
'@

$templates_base = @'
<!doctype html>
<html lang="en">
  <head>
    <meta charset="utf-8" />
    <meta name="viewport" content="width=device-width,initial-scale=1" />
    <title>Grocery Mart</title>
    <link href="https://cdn.jsdelivr.net/npm/bootstrap@5.3.2/dist/css/bootstrap.min.css" rel="stylesheet">
    <link href="https://cdnjs.cloudflare.com/ajax/libs/font-awesome/6.5.0/css/all.min.css" rel="stylesheet">
    <link rel="stylesheet" href="{{ url_for('"'"'static'"'"', filename='css/styles.css') }}">
  </head>
  <body>
    <nav class="navbar navbar-expand-lg navbar-dark bg-primary">
      <div class="container">
        <a class="navbar-brand" href="{{ url_for('"'"'index'"'"') }}"><i class="fa-solid fa-cart-shopping"></i> Grocery Mart</a>
        <div class="collapse navbar-collapse">
          <form class="d-flex mx-auto" action="{{ url_for('"'"'index'"'"') }}" method="get" role="search">
            <input class="form-control me-2" name="q" placeholder="Search items..." value="{{ q if q is defined else '' }}">
            <button class="btn btn-light" type="submit">Search</button>
          </form>
          <ul class="navbar-nav ms-auto">
            {% if current_user.is_authenticated %}
              <li class="nav-item"><a class="nav-link" href="#">Hi, {{ current_user.username }}</a></li>
              {% if current_user.role == '"'"'cashier'"'"' %}
                <li class="nav-item"><a class="nav-link" href="{{ url_for('"'"'cashier_dashboard'"'"') }}">Cashier</a></li>
              {% else %}
                <li class="nav-item"><a class="nav-link" href="{{ url_for('"'"'customer_dashboard'"'"') }}">Customer</a></li>
              {% endif %}
              <li class="nav-item"><a class="nav-link" href="{{ url_for('"'"'logout'"'"') }}">Logout</a></li>
            {% else %}
              <li class="nav-item"><a class="nav-link" href="{{ url_for('"'"'login'"'"') }}">Login</a></li>
              <li class="nav-item"><a class="nav-link" href="{{ url_for('"'"'register'"'"') }}">Register</a></li>
            {% endif %}
          </ul>
        </div>
      </div>
    </nav>

    <div class="container my-4">
      {% with messages = get_flashed_messages(with_categories=true) %}
      {% if messages %}
      {% for category, msg in messages %}
        <div class="alert alert-{{ category }} alert-dismissible fade show" role="alert">
          {{ msg }}
          <button type="button" class="btn-close" data-bs-dismiss="alert"></button>
        </div>
      {% endfor %}
      {% endif %}
      {% endwith %}
      {% block content %}{% endblock %}
    </div>

    <footer class="bg-light py-4 mt-5">
      <div class="container text-center">
        <small class="text-muted">© Grocery Mart — Beautiful and simple demo shop</small>
      </div>
    </footer>

    <script src="https://cdn.jsdelivr.net/npm/bootstrap@5.3.2/dist/js/bootstrap.bundle.min.js"></script>
    <script src="{{ url_for('"'"'static'"'"', filename='js/main.js') }}"></script>
  </body>
</html>
'@

$templates_index = @'
{% extends "base.html" %}
{% block content %}
<div class="row">
  <div class="col-lg-8">
    <div class="row g-3">
      {% for item in items %}
      <div class="col-md-6">
        <div class="card h-100 shadow-sm">
          <img src="{{ item.image }}" class="card-img-top" alt="{{ item.name }}">
          <div class="card-body">
            <h5 class="card-title">{{ item.name }}</h5>
            <p class="card-text text-muted small">{{ item.description }}</p>
            <div class="d-flex justify-content-between align-items-center">
              <div>
                <strong class="text-primary">${{ '%.2f'|format(item.price) }}</strong>
                <span class="text-muted small"> · {{ item.stock }} in stock</span>
              </div>
              <div>
                <button class="btn btn-sm btn-outline-primary add-to-cart" data-id="{{ item.id }}" data-name="{{ item.name }}" data-price="{{ item.price }}">Add</button>
              </div>
            </div>
          </div>
        </div>
      </div>
      {% endfor %}
    </div>
  </div>

  <div class="col-lg-4">
    <div class="card sticky-top" style="top: 20px;">
      <div class="card-body">
        <h5 class="card-title"><i class="fa-solid fa-basket-shopping"></i> Cart</h5>
        <div id="cart-contents">
          <p class="text-muted">Your cart is empty</p>
        </div>
        <div class="mt-3 d-grid">
          <button id="checkout-btn" class="btn btn-success">Checkout</button>
        </div>
      </div>
    </div>
  </div>
</div>
{% endblock %}
'@

$templates_login = @'
{% extends "base.html" %}
{% block content %}
<div class="row justify-content-center">
  <div class="col-md-6 col-lg-4">
    <div class="card shadow-sm">
      <div class="card-body">
        <h4 class="card-title mb-3">Login</h4>
        <form method="post" action="{{ url_for('"'"'login'"'"') }}">
          <div class="mb-3">
            <label class="form-label">Username</label>
            <input name="username" required class="form-control">
          </div>
          <div class="mb-3">
            <label class="form-label">Password</label>
            <input name="password" type="password" required class="form-control">
          </div>
          <div class="d-grid">
            <button class="btn btn-primary">Login</button>
          </div>
        </form>
        <hr>
        <p class="small text-center">Don't have an account? <a href="{{ url_for('"'"'register'"'"') }}">Register</a></p>
      </div>
    </div>
  </div>
</div>
{% endblock %}
'@

$templates_register = @'
{% extends "base.html" %}
{% block content %}
<div class="row justify-content-center">
  <div class="col-md-6 col-lg-5">
    <div class="card shadow-sm">
      <div class="card-body">
        <h4 class="card-title mb-3">Register</h4>
        <form method="post" action="{{ url_for('"'"'register'"'"') }}">
          <div class="mb-3">
            <label class="form-label">Username</label>
            <input name="username" required class="form-control">
          </div>
          <div class="mb-3">
            <label class="form-label">Password</label>
            <input name="password" type="password" required class="form-control">
          </div>
          <div class="mb-3">
            <label class="form-label">Role</label>
            <select name="role" class="form-select">
              <option value="customer" selected>Customer</option>
              <option value="cashier">Cashier</option>
            </select>
            <div class="form-text">Choose <strong>Cashier</strong> if you want to add items.</div>
          </div>
          <div class="d-grid">
            <button class="btn btn-success">Create Account</button>
          </div>
        </form>
      </div>
    </div>
  </div>
</div>
{% endblock %}
'@

$templates_customer = @'
{% extends "base.html" %}
{% block content %}
<div class="text-center">
  <h2>Welcome, {{ current_user.username }}!</h2>
  <p class="text-muted">Browse items and add to cart on the homepage.</p>
  <a class="btn btn-primary" href="{{ url_for('"'"'index'"'"') }}">Shop Now</a>
</div>
{% endblock %}
'@

$templates_cashier = @'
{% extends "base.html" %}
{% block content %}
<div class="d-flex justify-content-between align-items-center mb-3">
  <h3>Your Inventory</h3>
  <a class="btn btn-outline-primary" href="{{ url_for('"'"'add_item'"'"') }}">+ Add Item</a>
</div>
<div class="row g-3">
  {% for item in items %}
  <div class="col-md-4">
    <div class="card h-100">
      <img src="{{ item.image }}" class="card-img-top" style="height:160px; object-fit:cover">
      <div class="card-body">
        <h5 class="card-title">{{ item.name }}</h5>
        <p class="small text-muted">{{ item.description }}</p>
        <div class="d-flex justify-content-between">
          <div><strong>${{ '%.2f'|format(item.price) }}</strong></div>
          <div class="text-muted">{{ item.stock }} pcs</div>
        </div>
      </div>
    </div>
  </div>
  {% else %}
  <p class="text-muted">No items yet. Add one above.</p>
  {% endfor %}
</div>
{% endblock %}
'@

$templates_add_item = @'
{% extends "base.html" %}
{% block content %}
<div class="row justify-content-center">
  <div class="col-md-8">
    <div class="card shadow-sm">
      <div class="card-body">
        <h4 class="card-title">Add new item</h4>
        <form method="post" action="{{ url_for('"'"'add_item'"'"') }}">
          <div class="mb-3">
            <label class="form-label">Name</label>
            <input name="name" required class="form-control">
          </div>
          <div class="mb-3">
            <label class="form-label">Price</label>
            <input name="price" type="number" step="0.01" required class="form-control">
          </div>
          <div class="mb-3">
            <label class="form-label">Stock</label>
            <input name="stock" type="number" required class="form-control">
          </div>
          <div class="mb-3">
            <label class="form-label">Image URL (optional)</label>
            <input name="image" class="form-control">
          </div>
          <div class="mb-3">
            <label class="form-label">Description</label>
            <textarea name="description" class="form-control"></textarea>
          </div>
          <div class="d-grid">
            <button class="btn btn-primary">Add Item</button>
          </div>
        </form>
      </div>
    </div>
  </div>
</div>
{% endblock %}
'@

$css = @'
body {
  background: linear-gradient(180deg,#f8fafc, #ffffff);
}
.card-img-top {
  height: 180px;
  object-fit: cover;
}
.navbar-brand i {
  margin-right: 8px;
}
.sticky-top .card {
  max-height: 70vh;
  overflow: auto;
}
#cart-contents ul { list-style:none; padding-left:0; }
'@

$js = @'
// Simple cart using localStorage
const CART_KEY = "grocery_cart_v1"

function loadCart() {
  try {
    return JSON.parse(localStorage.getItem(CART_KEY) || "[]")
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
  const el = document.getElementById("cart-contents")
  if (!el) return
  const cart = loadCart()
  if (cart.length === 0) {
    el.innerHTML = "<p class=\"text-muted\">Your cart is empty</p>"
    return
  }
  let html = "<ul class=\"mb-0\">"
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

document.addEventListener("DOMContentLoaded", () => {
  renderCart()
  document.querySelectorAll(".add-to-cart").forEach(btn => {
    btn.addEventListener("click", (e) => {
      const id = btn.dataset.id
      const name = btn.dataset.name
      const price = parseFloat(btn.dataset.price)
      addToCart({id, name, price})
      // tiny feedback
      btn.classList.remove("btn-outline-primary")
      btn.classList.add("btn-success")
      setTimeout(()=>{ btn.classList.add("btn-outline-primary"); btn.classList.remove("btn-success") }, 600)
    })
  })

  const checkoutBtn = document.getElementById("checkout-btn")
  if (checkoutBtn) {
    checkoutBtn.addEventListener("click", async () => {
      const cart = loadCart()
      if (cart.length === 0) { alert("Cart empty"); return }
      // send to server for processing
      try {
        const resp = await fetch("/checkout", {
          method: "POST",
          headers: {"Content-Type":"application/json"},
          body: JSON.stringify({cart})
        })
        const j = await resp.json()
        if (resp.ok && j.ok) {
          alert("Order successful! Total: $" + j.total.toFixed(2))
          localStorage.removeItem(CART_KEY)
          renderCart()
          window.location.reload()
        } else {
          alert("Checkout failed: " + (j.msg || "unknown"))
        }
      } catch (err) {
        alert("Checkout error: " + err.message)
      }
    })
  }
})
'@

# Write files
Write-File "README.md" $readme
Write-File "requirements.txt" $requirements
Write-File ".gitignore" $gitignore
Write-File "app.py" $app_py
Write-File "models.py" $models_py

Write-File "templates/base.html" $templates_base
Write-File "templates/index.html" $templates_index
Write-File "templates/login.html" $templates_login
Write-File "templates/register.html" $templates_register
Write-File "templates/customer_dashboard.html" $templates_customer
Write-File "templates/cashier_dashboard.html" $templates_cashier
Write-File "templates/add_item.html" $templates_add_item

Write-File "static/css/styles.css" $css
Write-File "static/js/main.js" $js

Write-Host ""
Write-Host "All files created. Add an image to static/images/placeholder.png (optional)."
Write-Host "Next steps (suggested):"
Write-Host "  1) git init (if needed), git add ., git commit -m 'Add grocery starter app'"
Write-Host "  2) Create a repo on GitHub and push, or add remote and push branch"
Write-Host "  3) Create a Python venv and install dependencies: pip install -r requirements.txt"
Write-Host "  4) Initialize DB: flask --app app.py db_init"
Write-Host "  5) Run: flask --app app.py run"