# Charts

Observable Plot, from JSON

---

## Orders by team

```plot, [.description: "Beta has seven orders, compared with four for Alpha."]
{
  "width": 480,
  "height": 280,
  "title": "Orders by team",
  "subtitle": "This quarter",
  "caption": "Source: team records",
  "color": {"legend": true},
  "data": [
    {"team": "Alpha", "orders": 4},
    {"team": "Beta", "orders": 7},
    {"team": "Gamma", "orders": 5}
  ],
  "marks": [
    {"type": "barY", "options": {"x": "team", "y": "orders", "fill": "team"}},
    {"type": "ruleY", "data": [0]}
  ]
}
```

---

## Revenue over time

```plot
{
  "title": "Weekly revenue",
  "caption": "data/sales.csv, typed with dataTypes",
  "dataFile": "data/sales.csv",
  "dataTypes": {"id": "string", "date": "date", "revenue": "number"},
  "y": {"grid": true},
  "color": {"legend": true},
  "marks": [
    {"type": "lineY", "options": {"x": "date", "y": "revenue", "stroke": "region"}},
    {"type": "dot", "options": {"x": "date", "y": "revenue", "fill": "region"}}
  ]
}
```

---

## Revenue by region

```plot
{
  "title": "Total revenue by region",
  "dataFile": "data/sales.csv",
  "marks": [
    {"type": "barY",
     "transform": {"type": "groupX", "outputs": {"y": "sum"}},
     "options": {"x": "region", "y": "revenue", "fill": "region"}},
    {"type": "ruleY", "data": [0]}
  ]
}
```

---

## Units per order

```plot
{
  "title": "How many units per order",
  "subtitle": "Histogram, bins of 20",
  "dataFile": "data/sales.csv",
  "marks": [
    {"type": "rectY",
     "transform": {"type": "binX", "outputs": {"y": "count"}},
     "options": {"x": "units", "thresholds": [0, 20, 40, 60], "domain": [0, 60]}},
    {"type": "ruleY", "data": [0]}
  ]
}
```

---

## Continuous colour

```plot
{
  "dataFile": "data/sales.csv",
  "color": {"legend": true, "label": "Units"},
  "marks": [
    {"type": "dot", "options": {"x": "revenue", "y": "units", "fill": "units", "r": 6}}
  ]
}
```

---

## A missing dataset

```plot
{
  "dataFile": "data/missing.csv",
  "marks": [{"type": "barY", "options": {"x": "a", "y": "b"}}]
}
```
