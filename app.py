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