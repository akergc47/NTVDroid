#!/usr/bin/env python3
"""Genera apps.json: la fuente de NTVDroid para SideStore, AltStore y atvloadly.

Uso: make_source.py <owner/repo> <tag> <versión> <compilación> <ruta del ipa> <notas>
El flujo de compilación la guarda en la raíz del repo después de cada Release,
así que la dirección fija es:
https://raw.githubusercontent.com/<owner/repo>/main/apps.json
"""
import datetime
import os
import json
import sys

repo, tag, version, build, ipa, notes = sys.argv[1:7]
owner = repo.split("/")[0]
source = {
    "name": "NTVDroid",
    "identifier": f"io.github.{owner.lower()}.ntvdroid",
    "subtitle": "NuvioTVOS con mapas de sagas",
    "website": f"https://github.com/{repo}",
    "iconURL": f"https://raw.githubusercontent.com/{repo}/main/nuviotvos-icon.png",
    "tintColor": "007AFF",
    "apps": [{
        "name": "NTVDroid",
        "bundleIdentifier": "com.akergc47.ntvdroid",
        "developerName": owner,
        "subtitle": "Nuvio para Apple TV con sagas",
        "localizedDescription": (
            "NuvioTVOS con mapas de sagas: fila Sagas en el inicio, portadas «Saga - X» "
            "en la búsqueda y en las fichas, y mapa de cada saga con tu progreso. "
            "App de Apple TV (tvOS 18 o más nuevo)."
        ),
        "iconURL": f"https://raw.githubusercontent.com/{repo}/main/nuviotvos-icon.png",
        "tintColor": "007AFF",
        "category": "entertainment",
        "screenshots": [],
        "versions": [{
            "version": version,
            "buildVersion": build,
            "date": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
            "localizedDescription": notes or f"Compilación {build}",
            "downloadURL": f"https://github.com/{repo}/releases/download/{tag}/{os.path.basename(ipa)}",
            "size": os.path.getsize(ipa),
            "minOSVersion": "18.0",
        }],
        "appPermissions": {
            "entitlements": ["com.apple.security.application-groups"],
            "privacy": {},
        },
    }],
    "news": [],
}
with open("apps.json", "w") as f:
    json.dump(source, f, indent=2, ensure_ascii=False)
    f.write("\n")
print(json.dumps(source, indent=2, ensure_ascii=False))
