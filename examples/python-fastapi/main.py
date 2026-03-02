"""Sample FastAPI application for the Python backend container."""

from fastapi import FastAPI, HTTPException

app = FastAPI(title="Homelab Python Backend")

# In-memory item store
items: list[dict] = []


@app.get("/")
def root():
    return {"message": "Welcome to the Homelab Python Backend"}


@app.get("/health")
def health():
    return {"status": "ok"}


@app.get("/items")
def list_items():
    return items


@app.post("/items", status_code=201)
def create_item(item: dict):
    item["id"] = len(items) + 1
    items.append(item)
    return item


@app.get("/items/{item_id}")
def get_item(item_id: int):
    for item in items:
        if item.get("id") == item_id:
            return item
    raise HTTPException(status_code=404, detail="Item not found")


@app.delete("/items/{item_id}", status_code=204)
def delete_item(item_id: int):
    for i, item in enumerate(items):
        if item.get("id") == item_id:
            items.pop(i)
            return
    raise HTTPException(status_code=404, detail="Item not found")
