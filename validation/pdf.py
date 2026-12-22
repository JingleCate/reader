"""Synthetic, image-heavy PDF. PyMuPDF baseline only, not a PDF.js benchmark."""
import json
import random
import tempfile
import time
from pathlib import Path
import pymupdf as pdf

with tempfile.TemporaryDirectory(prefix="reader-pdf-") as folder:
    path = Path(folder) / "scan.pdf"
    rng = random.Random(42)
    with pdf.open() as doc:
        for i in range(48):
            page = doc.new_page(width=600, height=800)
            img = pdf.Pixmap(pdf.csGRAY, 1200, 1600, rng.randbytes(1200*1600), False)
            page.insert_image(page.rect, pixmap=img)
            page.insert_text((40, 60), f"Page {i+1}")
        doc.save(path)
    start = time.perf_counter()
    with pdf.open(path) as doc:
        assert len(doc) == 48
        for i in (0, 23, 47):
            loc = json.loads(json.dumps(dict(page=i, y=0.625)))
            page = doc[loc['page']]
            assert f"Page {i+1}" in page.get_text()
            y = round(loc["y"]*page.rect.height)
            clip = pdf.Rect(0, y, 300, y+150)
            for zoom in (1, 2):
                pix = page.get_pixmap(matrix=pdf.Matrix(zoom,zoom), clip=clip)
                assert (pix.width,pix.height,pix.y)==(300*zoom,150*zoom,500*zoom)
    print(f"PyMuPDF {pdf.VersionBind} bytes={path.stat().st_size} pages=48 open + 6 clips={(time.perf_counter()-start)*1000:.1f}ms OK")
