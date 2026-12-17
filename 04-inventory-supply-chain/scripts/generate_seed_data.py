"""Generate deterministic synthetic seed data as SQL INSERT statements.

Synthetic retail inventory data (no real company data), shaped so inventory
analysis has something to find:

- 60 products, 4 warehouses, 8 suppliers with different promised lead times.
- Demand is Pareto-shaped: a few fast movers drive most sales, a long tail
  sells slowly, and a handful of products are effectively dead stock.
- The 2026-06-30 snapshot mixes healthy cover, near-stockout lines,
  overstocked lines and dead stock tying up cash.
- Purchase orders Jan-Jun 2026 arrive early, on time or late depending on
  the supplier, sometimes short-shipped, a few still in transit.

Run:  python3 scripts/generate_seed_data.py   (rewrites sql/02_seed_data.sql)
"""
import random
from datetime import date, timedelta
from pathlib import Path

rng = random.Random(20261220)
OUT = Path(__file__).resolve().parent.parent / "sql" / "02_seed_data.sql"
START, SNAPSHOT = date(2026, 1, 1), date(2026, 6, 30)
DAYS = (SNAPSHOT - START).days + 1  # 181 days of movement history

SUPPLIERS = [  # name, country, promised lead days, typical lateness (days)
    ("Shenzhen BrightTech", "China", 28, 1),
    ("Pune Components Ltd", "India", 14, -2),
    ("Bavaria Werk GmbH", "Germany", 21, -4),
    ("Austin Supply Co", "USA", 10, -3),
    ("Ho Chi Minh Plastics", "Vietnam", 24, 0),
    ("Gdansk Metalworks", "Poland", 18, -3),
    ("Seoul Semi Systems", "South Korea", 20, -1),
    ("Jaipur Textiles", "India", 12, 2),
]
WAREHOUSES = [("North DC", "Delhi", 0.92), ("West DC", "Mumbai", 0.78),
              ("South DC", "Bengaluru", 0.64), ("East DC", "Kolkata", 0.47)]
# target utilisation per warehouse, capacity is derived from generated stock
CATALOGUE = {
    "Electronics": ["Wireless Headphones", "Bluetooth Speaker", "Smart Watch",
                    "Mechanical Keyboard", "USB-C Dock", "Webcam HD", "Power Bank",
                    "Monitor 27in", "Noise-Cancel Earbuds", "Tablet Stand",
                    "Smart Plug", "LED Strip Lights"],
    "Home": ["Desk Lamp", "Air Purifier", "Throw Blanket", "Plant Pot Set",
             "Scented Candle", "Storage Box", "Wall Clock", "Humidifier",
             "Vacuum Flask", "Cushion Cover", "Picture Frame", "Laundry Basket"],
    "Office": ["Laptop Stand", "Ergonomic Chair", "Standing Desk", "Notebook Pack",
               "Desk Organiser", "Monitor Arm", "Whiteboard", "Filing Cabinet",
               "USB Hub", "Desk Pad", "Paper Shredder", "Cable Tray"],
    "Fitness": ["Yoga Mat", "Dumbbell Set", "Resistance Bands", "Smart Scale",
                "Foam Roller", "Jump Rope", "Gym Gloves", "Protein Shaker",
                "Exercise Ball", "Ankle Weights", "Pull-Up Bar", "Massage Gun"],
    "Kitchen": ["Coffee Maker", "Air Fryer", "Knife Set", "Cutting Board",
                "Electric Kettle", "Blender Pro", "Cast Iron Pan", "Spice Rack",
                "Lunch Box Set", "Water Filter", "Toaster Oven", "Mixing Bowls"],
}
WH_SHARE = [0.34, 0.28, 0.23, 0.15]  # demand split across warehouses


def poisson(lam: float) -> int:
    """Small Poisson sampler (Knuth) so low-demand lines can sell zero."""
    if lam <= 0:
        return 0
    if lam > 30:  # normal approximation is fine for fast movers
        return max(0, int(round(rng.gauss(lam, lam ** 0.5))))
    limit, k, prob = pow(2.718281828, -lam), 0, 1.0
    while True:
        prob *= rng.random()
        if prob <= limit:
            return k
        k += 1


def main() -> None:
    products = []  # dicts with demand profile, kept for generation only
    pid = 0
    for category, names in CATALOGUE.items():
        for name in names:
            pid += 1
            roll = rng.random()
            if roll < 0.13:
                daily_demand = rng.uniform(0.0, 0.02)      # dead / near-dead
                unit_cost = round(rng.uniform(15, 160), 2)
            elif roll < 0.45:
                daily_demand = rng.uniform(0.05, 0.6)      # slow tail
                unit_cost = round(rng.uniform(10, 180), 2)
            elif roll < 0.82:
                daily_demand = rng.uniform(0.6, 2.5)       # steady sellers
                unit_cost = round(rng.uniform(8, 120), 2)
            else:
                daily_demand = rng.uniform(2.5, 7.0)       # fast movers
                unit_cost = round(rng.uniform(5, 70), 2)
            unit_price = round(unit_cost * rng.uniform(1.35, 2.1), 2)
            products.append(dict(
                id=pid, sku=f"SKU-{pid:04d}", name=name, category=category,
                supplier=rng.randint(1, len(SUPPLIERS)),
                cost=unit_cost, price=unit_price, demand=daily_demand))

    movements, inventory = [], []
    movement_id = 0
    stock_by_wh = [0, 0, 0, 0]
    for p in products:
        cover_days = rng.choices(
            [rng.uniform(0, 6), rng.uniform(8, 20),
             rng.uniform(25, 70), rng.uniform(90, 220)],
            weights=[18, 22, 42, 18])[0]
        for wh in range(4):
            wh_demand = p["demand"] * WH_SHARE[wh]
            # Weekly aggregated sale movements over the 181-day window.
            week = START
            while week <= SNAPSHOT:
                qty = poisson(wh_demand * 7)
                if qty > 0:
                    movement_id += 1
                    movements.append((movement_id, p["id"], wh + 1,
                                      min(week + timedelta(days=rng.randint(0, 6)), SNAPSHOT),
                                      "Sale", -qty))
                    if rng.random() < 0.08:  # occasional return
                        movement_id += 1
                        movements.append((movement_id, p["id"], wh + 1,
                                          min(week + timedelta(days=rng.randint(0, 6)), SNAPSHOT),
                                          "Return", max(1, qty // 10)))
                week += timedelta(days=7)
            # Monthly restocks roughly matching demand, skipped for dead lines.
            if p["demand"] > 0.05:
                for m in range(6):
                    movement_id += 1
                    qty = max(1, int(round(wh_demand * 30 * rng.uniform(0.7, 1.25))))
                    movements.append((movement_id, p["id"], wh + 1,
                                      date(2026, m + 1, rng.randint(2, 24)),
                                      "Restock", qty))
            # Snapshot: cover target varies, so alerts / overstock both exist.
            lead = SUPPLIERS[p["supplier"] - 1][2]
            reorder_point = int(round(wh_demand * (lead + 5)))
            if p["demand"] <= 0.02:
                on_hand = rng.randint(8, 50)               # dead stock pile
            else:
                on_hand = int(round(wh_demand * cover_days * rng.uniform(0.7, 1.3)))
            inventory.append((p["id"], wh + 1, on_hand, reorder_point,
                              SNAPSHOT - timedelta(days=rng.randint(0, 20))))
            stock_by_wh[wh] += on_hand

    warehouses = []
    for i, (name, city, target_util) in enumerate(WAREHOUSES):
        capacity = int(round(stock_by_wh[i] / target_util / 100.0)) * 100
        warehouses.append((i + 1, name, city, max(capacity, stock_by_wh[i] + 100)))

    purchase_orders = []
    for po_id in range(1, 161):
        p = rng.choice([x for x in products if x["demand"] > 0.05])
        _name, _country, promised, lateness = SUPPLIERS[p["supplier"] - 1]
        order_date = START + timedelta(days=rng.randint(0, DAYS - 15))
        expected = order_date + timedelta(days=promised)
        qty_ordered = max(10, int(round(p["demand"] * rng.uniform(25, 60))))
        if expected > SNAPSHOT - timedelta(days=3) and rng.random() < 0.7:
            received, qty_received = None, None            # still in transit
        else:
            received = expected + timedelta(days=int(round(rng.gauss(lateness, 3))))
            received = min(max(received, order_date + timedelta(days=3)), SNAPSHOT)
            fill = 1.0 if rng.random() < 0.8 else rng.uniform(0.55, 0.95)
            qty_received = int(round(qty_ordered * fill))
        purchase_orders.append((po_id, p["supplier"], p["id"], rng.randint(1, 4),
                                order_date, expected, received,
                                qty_ordered, qty_received))

    lines = [
        "-- Synthetic seed data generated by scripts/generate_seed_data.py (seed 20261220).",
        f"-- {len(products)} products, 4 warehouses, 8 suppliers, {len(movements)} stock",
        f"-- movements (Jan-Jun 2026), {len(purchase_orders)} purchase orders, snapshot 2026-06-30.",
        "",
        "INSERT INTO suppliers (supplier_id, supplier_name, country, promised_lead_days) VALUES",
        ",\n".join(f"({i}, '{n}', '{c}', {lead})"
                   for i, (n, c, lead, _late) in enumerate(SUPPLIERS, 1)) + ";",
        "",
        "INSERT INTO warehouses (warehouse_id, warehouse_name, city, capacity_units) VALUES",
        ",\n".join(f"({i}, '{n}', '{city}', {cap})" for i, n, city, cap in warehouses) + ";",
        "",
        "INSERT INTO products (product_id, sku, product_name, category, supplier_id, unit_cost, unit_price) VALUES",
        ",\n".join(f"({p['id']}, '{p['sku']}', '{p['name']}', '{p['category']}', "
                   f"{p['supplier']}, {p['cost']:.2f}, {p['price']:.2f})" for p in products) + ";",
        "",
        "INSERT INTO inventory (product_id, warehouse_id, quantity_on_hand, reorder_point, last_counted_date) VALUES",
        ",\n".join(f"({pid_}, {wh}, {qty}, {rop}, '{counted.isoformat()}')"
                   for pid_, wh, qty, rop, counted in inventory) + ";",
        "",
    ]
    for i in range(0, len(movements), 500):
        chunk = movements[i:i + 500]
        lines.append("INSERT INTO stock_movements (movement_id, product_id, warehouse_id, movement_date, movement_type, quantity_change) VALUES")
        lines.append(",\n".join(
            f"({mid}, {pid_}, {wh}, '{day.isoformat()}', '{mtype}', {qty})"
            for mid, pid_, wh, day, mtype, qty in chunk) + ";")
        lines.append("")

    def d(value):
        return f"'{value.isoformat()}'" if value else "NULL"

    lines.append("INSERT INTO purchase_orders (po_id, supplier_id, product_id, warehouse_id, order_date, expected_date, received_date, quantity_ordered, quantity_received) VALUES")
    lines.append(",\n".join(
        f"({po}, {sup}, {pid_}, {wh}, '{od.isoformat()}', '{ed.isoformat()}', "
        f"{d(rd)}, {qo}, {qr if qr is not None else 'NULL'})"
        for po, sup, pid_, wh, od, ed, rd, qo, qr in purchase_orders) + ";")
    lines.append("")
    OUT.write_text("\n".join(lines), encoding="utf-8")
    print(f"Wrote {OUT}: {len(products)} products, {len(movements)} movements, "
          f"{len(purchase_orders)} purchase orders")


if __name__ == "__main__":
    main()
