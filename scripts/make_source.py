#!/usr/bin/env python3
"""Actualiza apps.json: la fuente de NTVDroid para SideStore, AltStore y atvloadly.

Uso: make_source.py <tv|ios> <owner/repo> <tag> <versión> <compilación> <ruta del ipa> <notas>

La fuente trae dos apps: NTVDroid para Apple TV (tv) y NTVDroid para iPhone (ios).
Cada flujo de compilación actualiza solo la suya y deja la otra como estaba.
Se guarda en la raíz del repo, así que la dirección fija es:
https://raw.githubusercontent.com/<owner/repo>/main/apps.json
"""
import datetime
import json
import os
import sys

kind, repo, tag, version, build, ipa, notes = sys.argv[1:8]
if kind not in ("tv", "ios"):
    sys.exit("el primer argumento debe ser tv o ios")
owner = repo.split("/")[0]
icon = f"https://raw.githubusercontent.com/{repo}/main/nuviotvos-icon.png"

APPS = {
    "tv": {
        "name": "NTVDroid (Apple TV)",
        "bundleIdentifier": "com.akergc47.ntvdroid",
        "subtitle": "Nuvio para Apple TV con sagas",
        "localizedDescription": (
            "NuvioTVOS con mapas de sagas: fila Sagas en el inicio, portadas «Saga - X» "
            "en la búsqueda y en las fichas, y mapa de cada saga con tu progreso. "
            "App de Apple TV (tvOS 18 o más nuevo)."
        ),
        "minOSVersion": "18.0",
        "entitlements": ["com.apple.security.application-groups"],
    },
    "ios": {
        "name": "NTVDroid (iPhone)",
        "bundleIdentifier": "com.akergc47.ntvdroid.ios",
        "subtitle": "Nuvio para iPhone con sagas",
        "localizedDescription": (
            "Nuvio para iPhone con los mapas de sagas de NTVDroid: inicio de sesión de Nuvio "
            "con tus perfiles, complementos y catálogos, fila Sagas en el inicio, portadas "
            "«Saga - X» en la búsqueda y en las fichas, y el mapa de cada saga con tu progreso. "
            "App de iPhone (iOS 16.1 o más nuevo)."
        ),
        "minOSVersion": "16.1",
        "entitlements": [],
    },
}
ORDER = ["ios", "tv"]
KEEP_VERSIONS = 5

try:
    with open("apps.json") as f:
        source = json.load(f)
except (OSError, ValueError):
    source = {}

existing = {a.get("bundleIdentifier"): a for a in source.get("apps", [])}


def entry(k):
    info = APPS[k]
    old = existing.get(info["bundleIdentifier"], {})
    versions = old.get("versions", [])
    if k == kind:
        new = {
            "version": version,
            "buildVersion": build,
            "date": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
            "localizedDescription": notes or f"Compilación {build}",
            "downloadURL": f"https://github.com/{repo}/releases/download/{tag}/{os.path.basename(ipa)}",
            "size": os.path.getsize(ipa),
            "minOSVersion": info["minOSVersion"],
        }
        versions = [new] + [v for v in versions if v.get("buildVersion") != build]
        versions = versions[:KEEP_VERSIONS]
    if not versions:
        return None
    return {
        "name": info["name"],
        "bundleIdentifier": info["bundleIdentifier"],
        "developerName": owner,
        "subtitle": info["subtitle"],
        "localizedDescription": info["localizedDescription"],
        "iconURL": icon,
        "tintColor": "007AFF",
        "category": "entertainment",
        "screenshots": [],
        "versions": versions,
        "appPermissions": {"entitlements": info["entitlements"], "privacy": {}},
    }


source = {
    "name": "NTVDroid",
    "identifier": f"io.github.{owner.lower()}.ntvdroid",
    "subtitle": "Nuvio con mapas de sagas, para iPhone y Apple TV",
    "website": f"https://github.com/{repo}",
    "iconURL": icon,
    "tintColor": "007AFF",
    "apps": [a for a in (entry(k) for k in ORDER) if a],
    "news": source.get("news", []),
}
with open("apps.json", "w") as f:
    json.dump(source, f, indent=2, ensure_ascii=False)
    f.write("\n")
print(json.dumps(source, indent=2, ensure_ascii=False))
