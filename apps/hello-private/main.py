import os

from flask import Flask, jsonify

app = Flask(__name__)


@app.get("/")
def index():
    return jsonify(
        message="Hello from private Cloud Run",
        service=os.environ.get("K_SERVICE"),
        revision=os.environ.get("K_REVISION"),
    )


@app.get("/healthz")
def healthz():
    return "ok"
