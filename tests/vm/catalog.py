"""Finds updates in the Microsoft Update Catalog and prints their titles and download links.

Usage: catalog.py <query> [regular expression for the title]     (first match only when given)
"""
import json, re, sys, time, urllib.parse, urllib.request

BASE = 'https://www.catalog.update.microsoft.com/'


def get(page, data=None):
    r = urllib.request.Request(BASE + page, data=data, headers={'User-Agent': 'Mozilla/5.0'})
    return urllib.request.urlopen(r, timeout=60).read().decode('utf-8', 'replace')


def search(query):
    html = get('Search.aspx?q=' + urllib.parse.quote(query))
    return [(i, ' '.join(re.sub('<[^>]+>', '', t).split())) for i, t in
            re.findall(r"<a id=['\"]([0-9a-f-]{36})_link['\"].*?>(.*?)</a>", html, re.S)]


def links(update):
    body = json.dumps([{'size': 0, 'languages': '', 'uidInfo': update, 'updateID': update}])
    html = get('DownloadDialog.aspx', urllib.parse.urlencode({'updateIDs': body}).encode())
    return sorted(set(re.findall(r"https?://[^'\"]+\.(?:msu|cab)", html)))


if __name__ == '__main__':
    if len(sys.argv) > 2:
        for attempt in range(8):   # the catalog sometimes answers with an empty or incomplete page
            if attempt: time.sleep(20)
            seen = search(sys.argv[1])
            found = [f for f in seen if re.search(sys.argv[2], f[1])][:1]
            if found: break
        else: sys.exit(f'nothing found: {sys.argv[1]}; last answer: {[t for _, t in seen]}')
        print(found[0][1], file=sys.stderr)
        print('\n'.join(links(found[0][0])))
    else:
        for i, t in search(sys.argv[1]): print(i, t)
