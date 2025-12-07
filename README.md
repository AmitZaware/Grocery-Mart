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
