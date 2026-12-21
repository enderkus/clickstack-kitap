#!/usr/bin/env python3
"""Kitabı yayın biçimlerine hazırlar.

kitap/*.md dosyalarından iki kaynak üretir:
  _yayin/mkdocs.yml ve _yayin/docs/   MkDocs Material sitesi
  _yayin/kitap/                        Pandoc için tek parça kitap.md (PDF ve EPUB bundan üretilir)

Bölümlerin sırası ve kısımları README.md'deki İçindekiler tablolarından okunur.
Kaynak dosyalara dokunmaz. Yalnızca Python standart kütüphanesini kullanır.
"""
import json
import os
import re
import shutil
import subprocess
from pathlib import Path

KOK = Path(__file__).resolve().parents[2]
ARAC = KOK / "araclar" / "yayin"
CIKTI = KOK / "_yayin"
AYAR = json.loads((ARAC / "kitap.json").read_text(encoding="utf-8"))


def depo_adi():
    """owner/depo: GitHub Actions'ta ortam değişkeninden, yerelde git remote'tan."""
    if os.environ.get("GITHUB_REPOSITORY"):
        return os.environ["GITHUB_REPOSITORY"]
    try:
        url = subprocess.run(["git", "-C", str(KOK), "remote", "get-url", "origin"],
                             capture_output=True, text=True, check=True).stdout.strip()
        m = re.search(r"github\.com[:/](.+?)(?:\.git)?$", url)
        if m:
            return m.group(1)
    except (subprocess.CalledProcessError, FileNotFoundError):
        pass
    return AYAR["varsayilan_depo"]


DEPO = depo_adi()
SAHIP, DEPO_AD = DEPO.split("/")
GH = f"https://github.com/{DEPO}"
SITE = f"https://{SAHIP.lower()}.github.io/{DEPO_AD}/"

# Kitaptaki "> **Not:** ..." kutuları ve sitede karşılık gelen Material kutu türleri
KUTULAR = {"Not": "note", "Dikkat": "warning", "İpucu": "tip", "Perde arkası": "info"}
KUTU_SINIF = {"Not": "not", "Dikkat": "dikkat", "İpucu": "ipucu", "Perde arkası": "perde-arkasi"}
KUTU_RE = re.compile(r"^\*\*(" + "|".join(map(re.escape, KUTULAR)) + r"):\*\*\s*(.*)$")
LISTE_RE = re.compile(r"^((?:[-*+]|\d+\.))\s")
KOD_YOL_RE = re.compile(r"(?<!\[)`((?:ornekler|araclar)/[^`\s]*)`(?!\]\()")
BASLIK_RE = re.compile(r"^#{1,5} ")


def kod_cizgisi(satir):
    """Satır bir kod bloğu çiti mi? (Alıntı içindeki '> ```' dahil.)"""
    return re.sub(r"^>\s?", "", satir).lstrip().startswith("```")


def kod_disinda(satirlar, islev):
    """Kod blokları dışındaki satırlara islev uygular."""
    cikti, kod = [], False
    for s in satirlar:
        if kod_cizgisi(s):
            kod = not kod
            cikti.append(s)
        else:
            cikti.append(s if kod else islev(s))
    return cikti


def yol_baglantisi(m):
    """`ornekler/...` ve `araclar/...` yollarını GitHub'daki karşılığına bağlar."""
    yol = m.group(1).rstrip("/")
    hedef = KOK / yol
    if not hedef.exists():
        return m.group(0)
    tur = "tree" if hedef.is_dir() else "blob"
    return f"[`{m.group(1)}`]({GH}/{tur}/main/{yol})"


def liste_girintisi(satirlar):
    """GitHub'ın kabul ettiği 2-3 boşluklu liste girintisini Python-Markdown'ın istediği 4 boşluğa çevirir."""
    cikti, taban, kod = [], None, False
    for s in satirlar:
        bos = not s.strip()
        if not kod and not bos and not s.startswith(" "):
            m = LISTE_RE.match(s)
            taban = len(m.group(1)) + 1 if m else None
        elif taban is not None and taban < 4 and not bos and s.startswith(" "):
            s = " " * (4 - taban) + s
        if kod_cizgisi(s):
            kod = not kod
        cikti.append(s)
    return cikti


def kutulari_donustur(satirlar, bicim):
    """'> **Not:** ...' alıntılarını sitede Material kutusuna, Pandoc'ta sınıflı bir div'e çevirir."""
    cikti, i, kod = [], 0, False
    while i < len(satirlar):
        s = satirlar[i]
        if not kod and s.startswith(">"):
            j = i
            while j < len(satirlar) and satirlar[j].startswith(">"):
                j += 1
            grup = [re.sub(r"^> ?", "", g) for g in satirlar[i:j]]
            m = KUTU_RE.match(grup[0])
            if not m:
                cikti += satirlar[i:j]
            elif bicim == "site":
                tur = m.group(1)
                govde = liste_girintisi([m.group(2)] + grup[1:])
                cikti += [f'!!! {KUTULAR[tur]} "{tur}"', ""]
                cikti += [("    " + g) if g.strip() else "" for g in govde]
            else:
                tur = m.group(1)
                cikti += [f"::: {{.kutu .{KUTU_SINIF[tur]}}}", f"**{tur}:** {m.group(2)}"]
                cikti += grup[1:] + [":::"]
            i = j
            continue
        if kod_cizgisi(s):
            kod = not kod
        cikti.append(s)
        i += 1
    return cikti


def icindekiler():
    """README'deki İçindekiler'den (önsöz dosyaları, [(kısım, [dosyalar])]) döndürür."""
    gruplar = []
    for satir in (KOK / "README.md").read_text(encoding="utf-8").splitlines():
        m = re.match(r"^\*\*((?:Kısım|Ekler).*?)\*\*\s*$", satir)
        if m:
            gruplar.append((m.group(1), []))
            continue
        m = re.search(r"\]\(kitap/([^)]+\.md)\)", satir)
        if m and gruplar:
            gruplar[-1][1].append(m.group(1))
    onsoz = [d for _, ds in gruplar for d in ds if d.startswith("00-")]
    for _, ds in gruplar:
        ds[:] = [d for d in ds if d not in onsoz]
    eksik = [d for d in onsoz + [d for _, ds in gruplar for d in ds] if not (KOK / "kitap" / d).exists()]
    if eksik:
        raise SystemExit(f"README'de olup kitap/ altında bulunmayan dosyalar: {eksik}")
    return onsoz, gruplar


def bolum_oku(dosya):
    satirlar = (KOK / "kitap" / dosya).read_text(encoding="utf-8").split("\n")
    return kod_disinda(satirlar, lambda s: KOD_YOL_RE.sub(yol_baglantisi, s))


def yaml_metni(deger):
    return json.dumps(deger, ensure_ascii=False)


# ---------------------------------------------------------------- site

def ana_sayfa():
    md = (KOK / "README.md").read_text(encoding="utf-8")
    md = re.sub(r"<!-- site:atla -->.*?<!-- /site:atla -->\n*", "", md, flags=re.S)
    md = md.replace("](kitap/", "](")
    # Depodaki diğer dosyalara verilen göreli bağlantılar sitede yok; GitHub'daki karşılıklarına çevir
    def depo_baglantisi(m):
        yol = m.group(1)
        if (KOK / "kitap" / yol).exists() or not (KOK / yol).exists():
            return m.group(0)
        return f"]({GH}/{'tree' if (KOK / yol).is_dir() else 'blob'}/main/{yol.rstrip('/')})"
    md = re.sub(r"\]\((?!https?:|#|mailto:)([^)#\s]+)\)", depo_baglantisi, md)
    md = re.sub(r"`(bolum-\d\d-[a-z0-9-]+)`",
                lambda m: f"[`{m.group(1)}`]({GH}/tree/main/ornekler/{m.group(1)})"
                if (KOK / "ornekler" / m.group(1)).is_dir() else m.group(0), md)
    satirlar = kod_disinda(md.split("\n"), lambda s: KOD_YOL_RE.sub(yol_baglantisi, s))
    md = "\n".join(satirlar)
    dosya = AYAR["dosya_adi"]
    indir = f"""<div class="indir" markdown>

![Kitabın kapağı](kapak.png){{ .kapak-kucuk }}

**Kitabı indirin:**

[PDF olarak indir](indir/{dosya}.pdf){{ .md-button .md-button--primary }}
[EPUB olarak indir](indir/{dosya}.epub){{ .md-button }}

Örnek kodlar, betikler ve kitabın kaynağı [GitHub'da]({GH}).

</div>

"""
    ilk_bolum = md.index("\n## ")
    return md[:ilk_bolum + 1] + indir + md[ilk_bolum + 1:]


def mkdocs_yml(onsoz, gruplar):
    nav = ["nav:", "  - Ana sayfa: index.md"]
    nav += [f"  - {d}" for d in onsoz]
    for baslik, ds in gruplar:
        nav.append(f"  - {yaml_metni(baslik)}:")
        nav += [f"      - {d}" for d in ds]
    return f"""# Bu dosya araclar/yayin/hazirla.py tarafından üretilir. Elle düzenlemeyin.
site_name: {yaml_metni(AYAR['baslik'])}
site_description: {yaml_metni(AYAR['aciklama'])}
site_url: {SITE}
site_author: {yaml_metni(AYAR['yazar'])}
copyright: {yaml_metni(f'{AYAR["telif"]} Yalnızca kişisel eğitim amacıyla kullanılabilir; kopyalanması ve satılması yasaktır. <a href="{GH}/blob/main/LICENSE.md">Lisans</a> · Yazar: <a href="{AYAR["yazar_baglanti"]}">{AYAR["yazar"]}</a>')}
repo_url: {GH}
repo_name: {DEPO}
docs_dir: docs
site_dir: site
strict: true
theme:
  name: material
  language: tr
  font: false
  icon:
    logo: material/book-open-page-variant
    repo: fontawesome/brands/github
  palette:
    - media: "(prefers-color-scheme: light)"
      scheme: default
      primary: custom
      accent: custom
      toggle:
        icon: material/weather-night
        name: Koyu temaya geç
    - media: "(prefers-color-scheme: dark)"
      scheme: slate
      primary: custom
      accent: custom
      toggle:
        icon: material/weather-sunny
        name: Açık temaya geç
  features:
    - navigation.sections
    - navigation.footer
    - navigation.top
    - navigation.tracking
    - toc.follow
    - search.highlight
    - search.suggest
    - content.code.copy
extra_css:
  - stil/site.css
extra:
  social:
    - icon: fontawesome/brands/linkedin
      link: {AYAR['yazar_baglanti']}
      name: {yaml_metni(AYAR['yazar'] + ' (LinkedIn)')}
    - icon: fontawesome/brands/github
      link: {GH}
      name: Örnekler ve kaynak kod
plugins:
  - search:
      lang: [tr, en]
markdown_extensions:
  - admonition
  - attr_list
  - md_in_html
  - tables
  - pymdownx.superfences
  - pymdownx.highlight:
      anchor_linenums: true
  - pymdownx.inlinehilite
  - toc:
      permalink: true
      slugify: !!python/object/apply:pymdownx.slugs.slugify
        kwds:
          case: lower
validation:
  omitted_files: warn
  absolute_links: warn
  unrecognized_links: warn
  anchors: warn
""" + "\n".join(nav) + "\n"


def site_hazirla(onsoz, gruplar):
    docs = CIKTI / "docs"
    shutil.rmtree(docs, ignore_errors=True)
    docs.mkdir(parents=True)
    shutil.copytree(KOK / "kitap" / "gorseller", docs / "gorseller")
    (docs / "stil").mkdir()
    shutil.copy(ARAC / "sablon" / "site.css", docs / "stil" / "site.css")
    for d in onsoz + [d for _, ds in gruplar for d in ds]:
        satirlar = kutulari_donustur(bolum_oku(d), "site")
        (docs / d).write_text("\n".join(liste_girintisi(satirlar)), encoding="utf-8")
    (docs / "index.md").write_text(ana_sayfa(), encoding="utf-8")
    (CIKTI / "mkdocs.yml").write_text(mkdocs_yml(onsoz, gruplar), encoding="utf-8")


# ---------------------------------------------------------------- PDF ve EPUB

def kapak_govdesi():
    html = (ARAC / "sablon" / "kapak.html").read_text(encoding="utf-8")
    yazar = f'<div class="kapak-yazar">{AYAR["yazar"]}</div>' if AYAR["yazar"] else ""
    for ad, deger in [("BASLIK", AYAR["baslik"].replace(" ClickStack", "<br>ClickStack")),
                      ("ALT_BASLIK", AYAR["alt_baslik"]), ("SURUM", AYAR["surum_notu"]),
                      ("YAZAR", yazar)]:
        html = html.replace(f"%{ad}%", deger)
    return html


def kunye():
    """Kapaktan sonraki künye sayfası: PDF için HTML, EPUB için Markdown."""
    dosya = AYAR["dosya_adi"]
    satirlar = [
        ("Yazar", AYAR["yazar"], AYAR["yazar_baglanti"]),
        ("Test edilen sürüm", AYAR["surum_notu"], None),
        ("Web sürümü", SITE, SITE),
        ("Örnekler ve kaynak", GH, GH),
        ("PDF ve EPUB", f"{SITE}indir/{dosya}.pdf", f"{SITE}indir/{dosya}.pdf"),
    ]
    html = ['<div class="kunye">', f'<div class="kunye-baslik">{AYAR["baslik"]}</div>',
            f'<div class="kunye-alt">{AYAR["alt_baslik"]}</div>', '<dl>']
    md = ["::: {.kunye}", f"**{AYAR['baslik']}**\\", AYAR["alt_baslik"], ""]
    for ad, metin, baglanti in satirlar:
        deger = f'<a href="{baglanti}">{metin}</a>' if baglanti else metin
        html.append(f"<dt>{ad}</dt><dd>{deger}</dd>")
        md.append(f"{ad}: [{metin}]({baglanti})\\" if baglanti else f"{ad}: {metin}\\")
    md[-1] = md[-1].rstrip("\\")
    lisans = f"{GH}/blob/main/LICENSE.md"
    html += ["</dl>", f'<p class="kunye-telif">{AYAR["telif"]}<br>{AYAR["lisans_ozeti"]} '
             f'Ayrıntılar: <a href="{lisans}">{lisans}</a></p>', '<p class="kunye-not">Kitaptaki komutlar ve çıktılar, belirtilen sürümlerle gerçek bir ortamda '
             "çalıştırılarak alındı. Daha yeni sürümlerde ekranlar ve ayrıntılar farklı olabilir.</p>", "</div>"]
    md += ["", f"{AYAR['telif']} {AYAR['lisans_ozeti']} Ayrıntılar: [{GH}/blob/main/LICENSE.md]({GH}/blob/main/LICENSE.md)",
           "", "Kitaptaki komutlar ve çıktılar, belirtilen sürümlerle gerçek bir ortamda çalıştırılarak alındı. "
           "Daha yeni sürümlerde ekranlar ve ayrıntılar farklı olabilir.", ":::"]
    return "\n".join(html) + "\n", "\n".join(md) + "\n"


def kitap_hazirla(onsoz, gruplar):
    k = CIKTI / "kitap"
    shutil.rmtree(k, ignore_errors=True)
    k.mkdir(parents=True)
    shutil.copytree(KOK / "kitap" / "gorseller", k / "gorseller")
    shutil.copytree(ARAC / "yazitipleri", k / "yazitipleri")
    for css in (ARAC / "sablon").glob("*.css"):
        shutil.copy(css, k / css.name)

    def isle(dosya, kaydir):
        satirlar = kutulari_donustur(bolum_oku(dosya), "pandoc")
        # Bölümler kısımların altına girer (# -> ##, ## -> ###). Önsöz kısım dışında kalır;
        # yalnızca alt başlıkları bir düzey iner ki İçindekiler'de görünmesinler.
        desen = BASLIK_RE if kaydir else re.compile(r"^#{2,5} ")
        satirlar = kod_disinda(satirlar, lambda s: "#" + s if desen.match(s) else s)
        return "\n".join(satirlar)

    parcalar = [isle(d, False) for d in onsoz]
    for baslik, ds in gruplar:
        parcalar.append(f"# {baslik} {{.kisim}}")
        parcalar += [isle(d, True) for d in ds]
    (k / "kitap.md").write_text("\n\n".join(parcalar) + "\n", encoding="utf-8")

    meta = [f"title: {yaml_metni(AYAR['baslik'])}",
            f"subtitle: {yaml_metni(AYAR['alt_baslik'])}",
            "lang: tr-TR",
            f"description: {yaml_metni(AYAR['aciklama'])}",
            f"date: {yaml_metni(AYAR['surum_notu'].split('·')[-1].strip())}",
            "toc-title: İçindekiler",
            f"rights: {yaml_metni(AYAR['telif'] + ' ' + AYAR['lisans_ozeti'])}",
            f"identifier:\n  - scheme: URI\n    text: {GH}"]
    if AYAR["yazar"]:
        meta.append(f"author: {yaml_metni(AYAR['yazar'])}")
    (k / "meta.yaml").write_text("\n".join(meta) + "\n", encoding="utf-8")

    kunye_html, kunye_md = kunye()
    (k / "kunye.html").write_text(kunye_html, encoding="utf-8")
    (k / "kunye.md").write_text(kunye_md, encoding="utf-8")

    govde = kapak_govdesi()
    (k / "kapak.html").write_text(govde, encoding="utf-8")
    (k / "kapak-sayfa.html").write_text(
        '<!DOCTYPE html>\n<html lang="tr">\n<head>\n<meta charset="utf-8">\n'
        '<link rel="stylesheet" href="yazitipleri.css">\n<link rel="stylesheet" href="kapak.css">\n'
        f'</head>\n<body class="kapak-gorseli">\n{govde}\n</body>\n</html>\n', encoding="utf-8")


def main():
    onsoz, gruplar = icindekiler()
    CIKTI.mkdir(exist_ok=True)
    site_hazirla(onsoz, gruplar)
    kitap_hazirla(onsoz, gruplar)
    bolum = len(onsoz) + sum(len(ds) for _, ds in gruplar)
    print(f"   {bolum} dosya, {len(gruplar)} kısım; depo: {DEPO}")


if __name__ == "__main__":
    main()
