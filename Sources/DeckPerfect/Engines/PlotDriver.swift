import Foundation

extension WebVectorizer {
    /// The JavaScript that turns a `PlotSpec` request into a figure, inside the
    /// vectorising page.
    ///
    /// It only executes: the specification has already been checked in Swift.
    /// What it adds is what needs a browser — Plot itself, the revival of dates,
    /// the theme as CSS, and the measurement of the whole figure (titles,
    /// legends and caption grow it vertically; its width is the chart's).
    ///
    /// The categorical palette of the theme is applied only when the colour
    /// scale turns out to be categorical and the author gave neither `scheme`
    /// nor `range`: the chart is composed once to find out which scale Plot
    /// picks, and again with the palette. A continuous scale keeps Plot's
    /// interpolator — a ramp improvised from a few accent colours would misread.
    static let plotDriver = """
    window.deckperfectPlot = function (request) {
        var post = function (message) {
            window.webkit.messageHandlers.deckperfect.postMessage(message);
        };
        var fail = function (error) {
            post({ event: 'failed', error: String(error && error.message || error) });
        };
        try {
            var theme = request.theme || {};
            var revive = function (rows) {
                if (!Array.isArray(rows)) { return rows; }
                return rows.map(function (row) {
                    if (!row || typeof row !== 'object' || Array.isArray(row)) { return row; }
                    var out = {};
                    for (var key in row) {
                        var value = row[key];
                        out[key] = value && typeof value === 'object' && !Array.isArray(value)
                            && Object.keys(value).length === 1 && ('$date' in value)
                            ? new Date(value['$date']) : value;
                    }
                    return out;
                });
            };
            var shared = revive(request.data);
            var optionsOnly = { frame: true, graticule: true, sphere: true };

            if (typeof window.Plot === 'undefined') {
                throw new Error('Observable Plot is not loaded');
            }

            var build = function (palette) {
                var marks = request.marks.map(function (m) {
                    var make = window.Plot[m.type];
                    if (typeof make !== 'function') {
                        throw new Error('unknown mark type «' + m.type + '»');
                    }
                    var options = Object.assign({}, m.options || {});
                    if (m.transform) {
                        options = window.Plot[m.transform.type](m.transform.outputs, options);
                    }
                    if (m.data !== undefined) { return make(revive(m.data), options); }
                    if (m.inherit) { return make(shared, options); }
                    if (optionsOnly[m.type]) { return make(options); }
                    return make(undefined, options);
                });
                var options = Object.assign({}, request.options, { marks: marks, document: document });
                if (palette) {
                    options.color = Object.assign({}, options.color || {}, { range: palette });
                }
                return window.Plot.plot(options);
            };

            // Continuous legends are drawn by Plot on a canvas and embedded as a
            // bitmap: the colours it paints are recorded here, and the bitmap
            // is replaced below by a vector gradient with the same stops.
            var ramps = {};
            var createElement = document.createElement;
            document.createElement = function (tag, options) {
                var element = createElement.call(document, tag, options);
                if (String(tag).toLowerCase() !== 'canvas') { return element; }
                var painted = [];
                var getContext = element.getContext;
                element.getContext = function () {
                    var context = getContext.apply(element, arguments);
                    if (context && !context.deckperfectRecorded) {
                        var fillRect = context.fillRect;
                        context.fillRect = function (x, y, w, h) {
                            painted.push({ color: context.fillStyle, alpha: context.globalAlpha });
                            return fillRect.call(context, x, y, w, h);
                        };
                        context.deckperfectRecorded = true;
                    }
                    return context;
                };
                var toDataURL = element.toDataURL;
                element.toDataURL = function () {
                    var url = toDataURL.apply(element, arguments);
                    if (painted.length > 1) { ramps[url] = painted.slice(); }
                    return url;
                };
                return element;
            };
            var figure;
            try {
                figure = build(null);
            } finally {
                document.createElement = createElement;
            }
            var authored = request.options.color || {};
            if (theme.palette && theme.palette.length > 1 && !authored.scheme && !authored.range
                && !authored.interpolate && typeof figure.scale === 'function') {
                var scale = figure.scale('color');
                if (scale && (scale.type === 'ordinal' || scale.type === 'categorical')) {
                    document.createElement = function (tag, options) {
                        return createElement.call(document, tag, options);
                    };
                    try { figure = build(theme.palette); } finally { document.createElement = createElement; }
                }
            }

            var namespace = 'http://www.w3.org/2000/svg';
            var images = figure.querySelectorAll ? figure.querySelectorAll('image') : [];
            Array.prototype.forEach.call(images, function (image, index) {
                var href = image.getAttribute('xlink:href') || image.getAttribute('href')
                    || image.getAttributeNS('http://www.w3.org/1999/xlink', 'href');
                var painted = ramps[href];
                var svg = image.ownerSVGElement;
                if (!painted || !svg) { return; }
                var id = 'deckperfect-ramp-' + index;
                var gradient = document.createElementNS(namespace, 'linearGradient');
                gradient.setAttribute('id', id);
                var count = Math.min(painted.length, 64);
                for (var i = 0; i < count; i++) {
                    var sample = painted[Math.round(i * (painted.length - 1) / (count - 1))];
                    var stop = document.createElementNS(namespace, 'stop');
                    stop.setAttribute('offset', String(i / (count - 1)));
                    stop.setAttribute('stop-color', sample.color);
                    stop.setAttribute('stop-opacity', String(sample.alpha));
                    gradient.appendChild(stop);
                }
                var defs = document.createElementNS(namespace, 'defs');
                defs.appendChild(gradient);
                svg.insertBefore(defs, svg.firstChild);
                var rect = document.createElementNS(namespace, 'rect');
                ['x', 'y', 'width', 'height', 'opacity'].forEach(function (name) {
                    if (image.hasAttribute(name)) { rect.setAttribute(name, image.getAttribute(name)); }
                });
                rect.setAttribute('fill', 'url(#' + id + ')');
                image.parentNode.replaceChild(rect, image);
            });

            var width = request.options.width || 640;
            var style = document.getElementById('deckperfect-plot-style');
            if (!style) {
                style = document.createElement('style');
                style.id = 'deckperfect-plot-style';
                document.head.appendChild(style);
            }
            var font = theme.font || 'system-ui, sans-serif';
            var muted = theme.muted || theme.text;
            style.textContent = [
                '#deckperfect-plot { display: block; width: ' + width + 'px; margin: 0; padding: 0;',
                '  background: ' + request.background + '; color: ' + theme.text + ';',
                '  font-family: ' + font + '; font-size: ' + theme.fontSize + 'px;',
                '  --plot-background: ' + request.background + '; }',
                '#deckperfect-plot figure { margin: 0; padding: 0; }',
                '#deckperfect-plot svg { font-family: ' + font + '; font-size: ' + theme.axisSize + 'px;',
                '  color: ' + theme.text + '; overflow: visible; max-width: none; }',
                '#deckperfect-plot h2 { font-family: ' + (theme.titleFont || font) + ';',
                '  font-weight: ' + (theme.titleWeight || 700) + '; font-size: ' + theme.titleSize + 'px;',
                '  line-height: 1.2; color: ' + (theme.title || theme.text) + '; margin: 0 0 4px 0; }',
                '#deckperfect-plot h3 { font-family: ' + font + '; font-weight: normal;',
                '  font-size: ' + theme.subtitleSize + 'px; line-height: 1.25; color: ' + muted + ';',
                '  margin: 0 0 10px 0; }',
                '#deckperfect-plot figcaption { font-family: ' + font + '; font-size: ' + theme.captionSize + 'px;',
                '  line-height: 1.3; color: ' + muted + '; margin: 8px 0 0 0; }',
                '#deckperfect-plot div[class$="-swatches"], #deckperfect-plot div[class*="-swatches "] {',
                '  font-family: ' + font + '; font-size: ' + theme.fontSize + 'px; color: ' + theme.text + ';',
                '  margin-bottom: 8px; }',
            ].join('\\n');

            document.body.innerHTML = '';
            document.body.style.margin = '0';
            document.body.style.background = request.background;
            var root = document.createElement('div');
            root.id = 'deckperfect-plot';
            root.appendChild(figure);
            document.body.appendChild(root);

            var measure = function () {
                try {
                    var box = root.getBoundingClientRect();
                    post({ event: 'rendered', width: Math.ceil(box.width), height: Math.ceil(box.height) });
                } catch (error) { fail(error); }
            };
            if (document.fonts && document.fonts.ready) {
                document.fonts.ready.then(measure, measure);
            } else {
                measure();
            }
        } catch (error) {
            fail(error);
        }
    };
    """
}
