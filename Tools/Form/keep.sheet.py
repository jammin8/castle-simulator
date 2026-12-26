import sys
from PIL import Image, ImageDraw

out, columns, width = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
pictures = []
for path in sys.argv[4:]:
    p = Image.open(path).convert("RGB")
    p = p.resize((width, round(p.height * width / p.width)), Image.LANCZOS)
    ImageDraw.Draw(p).text((6, 4), path.split("/")[-1][:-4], fill=(220, 40, 0))
    pictures.append(p)
high = max(p.height for p in pictures)
rows = (len(pictures) + columns - 1) // columns
sheet = Image.new("RGB", (columns * width, rows * high), "white")
for i, p in enumerate(pictures):
    sheet.paste(p, (i % columns * width, i // columns * high))
sheet.save(out)
