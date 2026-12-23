theme: Zodiak, 1
language: it
title: Bonsai — l'arte di curare un albero in miniatura
slidenumbers: true
slide-transition: fade(0.4)

![](images/AVqh83jStMA.jpg)

[.footer: Foto: Kari Shea / Unsplash]
[.slidenumbers: false]

# [fit] Bonsai

## L'arte di curare un albero in miniatura

^ Sette slide, sette funzioni di deckperfect: titolo [fit] con lo sfondo filtrato dal tema, galleria, build step, grafico, diagramma, filtri fotografici e QR code.

---

![original](images/cadVx9KQktY.jpg)
![original](images/TYUS-cXzy50.jpg)
![original](images/DjA_4jmIzLw.jpg)

[.footer: Foto: Eric Prouzet, Mark Tegethoff, Tim Schmidbauer / Unsplash]

^ Tre immagini sullo stesso paragrafo diventano tre colonne di sfondo: una galleria senza layout da disegnare. Un bonsai è un albero vero, non una specie nana: vive decenni, ha stagioni, e quasi sempre vuole stare all'aperto.

---

![left original](images/iVidGVDkfhI.jpg)

[.footer: Foto: Priscilla Du Preez / Unsplash]
[.build-lists: true]

# Quattro gesti

- **Luce** — all'aperto, sole del mattino
- **Acqua** — quando il terriccio è asciutto, mai a calendario
- **Terriccio** — drenante: akadama, pomice, lapillo
- **Potatura** — mai più di un terzo della chioma

^ Con --present le voci compaiono una alla volta, e lo spazio è riservato dall'inizio: niente si sposta.

---

# Quanta acqua, mese per mese

```plot, [.description: "Le annaffiature crescono da una alla settimana in inverno a una al giorno in luglio e agosto."]
{
  "width": 720,
  "height": 300,
  "caption": "Indicativo: bonsai da esterno, clima temperato",
  "data": [
    {"mese": "Gen", "volte": 1}, {"mese": "Feb", "volte": 1},
    {"mese": "Mar", "volte": 2}, {"mese": "Apr", "volte": 3},
    {"mese": "Mag", "volte": 4}, {"mese": "Giu", "volte": 5},
    {"mese": "Lug", "volte": 7}, {"mese": "Ago", "volte": 7},
    {"mese": "Set", "volte": 4}, {"mese": "Ott", "volte": 3},
    {"mese": "Nov", "volte": 2}, {"mese": "Dic", "volte": 1}
  ],
  "y": {"label": "annaffiature a settimana", "domain": [0, 7]},
  "x": {"label": null},
  "marks": [
    {"type": "barY", "options": {"x": "mese", "y": "volte", "fill": "#c9a66b"}},
    {"type": "ruleY", "data": [0]}
  ]
}
```

^ Un grafico Observable Plot scritto in JSON: prende font e colori dal tema.

---

![right original](images/UUg4AEBMtns.jpg)

[.footer: Foto: Reza Amiri / Unsplash]

# Il ciclo dell'anno

```mermaid, [.description: Il ciclo dell'anno: rinvaso a fine inverno, crescita in primavera, acqua in estate, potatura in autunno, riposo in inverno.]
graph TD
  A(Rinvaso · fine inverno) --> B(Crescita · primavera)
  B --> C(Acqua · estate)
  C --> D(Potatura · autunno)
  D --> E(Riposo · inverno)
  E -.-> A
```

[.graph: look(excalidraw)]

^ Un diagramma Mermaid con il tratto disegnato a mano, nei colori della slide.

---

![blur(0.12) brightness(-0.22) saturation(0.7) vignette(0.6)](images/20q6_nIq9Q0.jpg)

[.footer: Foto: Bernd Dittrich / Unsplash]

# Un bonsai non è mai finito

^ I filtri si compongono nel testo alternativo dell'immagine: qui sfocatura, luminosità, saturazione e vignettatura, per far leggere il titolo.

---

# Crediti

[.column]

Foto da [Unsplash](https://unsplash.com), con la [Unsplash License](https://unsplash.com/license).

- [Kari Shea](https://unsplash.com/photos/AVqh83jStMA)
- [Eric Prouzet](https://unsplash.com/photos/cadVx9KQktY)
- [Mark Tegethoff](https://unsplash.com/photos/TYUS-cXzy50)
- [Tim Schmidbauer](https://unsplash.com/photos/DjA_4jmIzLw)
- [Priscilla Du Preez](https://unsplash.com/photos/iVidGVDkfhI)
- [Reza Amiri](https://unsplash.com/photos/UUg4AEBMtns)
- [Bernd Dittrich](https://unsplash.com/photos/20q6_nIq9Q0)

[.column]

Fatto con [deckperfect](http://blog.r6i.it/deckperfect/)

```qr, [.description: Apri il sito di deckperfect]
http://blog.r6i.it/deckperfect/
```
