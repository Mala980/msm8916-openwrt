'use strict';
'require view';
'require fs';
'require ui';
'require uci';
'require poll';

function readUdcState(gadget) {
    return L.resolveDefault(fs.read('/sys/kernel/config/usb_gadget/' + gadget + '/UDC'), '')
        .then(function(udc) {
            udc = (udc || '').trim();
            if (!udc)
                return Promise.resolve({ udc: '', state: 'unbound' });
            return L.resolveDefault(fs.read('/sys/class/udc/' + udc + '/state'), '')
                .then(function(state) {
                    return { udc: udc, state: (state || '').trim() || 'unknown' };
                });
        })
        .catch(function() {
            return { udc: '', state: 'unknown' };
        });
}

function formatUdcState(info) {
    var state = info.state || 'unknown';
    var color = 'red';
    var note = '';

    if (state == 'configured') {
        color = 'green';
    } else if (state == 'not attached' || state == 'suspended') {
        color = 'orange';
        note = ' (' + _('waiting for USB host') + ')';
    } else if (state == 'unbound') {
        note = ' (' + _('gadget not bound') + ')';
    } else {
        note = ' (' + _('not configured') + ')';
    }

    return E('span', { 'style': 'color: ' + color },
        '● ' + (info.udc ? info.udc + ': ' : '') + state + note);
}

return view.extend({
    load: function() {
        return uci.load('usbgadget').then(function() {
            var gadget = uci.get('usbgadget', 'usb', 'gadget_name') || 'g1';
            return Promise.all([
                L.resolveDefault(fs.stat('/dev/hidg0'), null),
                L.resolveDefault(fs.stat('/usr/bin/hid-typing'), null),
                readUdcState(gadget)
            ]).then(function(data) {
                return [ gadget, data[0], data[1], data[2] ];
            });
        });
    },

    render: function(data) {
        var gadgetName = data[0];
        var hidEnabled = (uci.get('usbgadget', 'hid', 'enabled') == '1');
        var hidType = uci.get('usbgadget', 'hid', 'type') || 'keyboard';
        var autoRecover = uci.get('usbgadget', 'usb', 'auto_recover');
        if (autoRecover == null)
            autoRecover = '1';
        var hidNode = data[1];
        var hasTool = data[2] != null;
        var udcInfo = data[3];

        var DEV = '/dev/hidg0';
        var TOOL = '/usr/bin/hid-typing';

        var delayInput = E('input', {
            'class': 'cbi-input-text',
            'type': 'number',
            'min': '1',
            'max': '1000',
            'value': '12',
            'style': 'width: 6em;'
        });

        var textArea = E('textarea', {
            'class': 'cbi-input-textarea',
            'rows': '6',
            'placeholder': _('Text to type on the host (US keyboard layout)…'),
            'style': 'width: 100%; font-family: monospace;'
        });

        var output = E('pre', {
            'style': 'display: none; white-space: pre-wrap; margin-top: 1em;'
        });

        function showResult(res) {
            var msg = (res.stdout || '') + (res.stderr || '');
            if (res.code === 0) {
                if (msg)
                    output.textContent = msg;
                ui.addNotification(null, E('p', _('Keystrokes sent')), 'info');
            } else {
                if (msg.indexOf('Cannot send after socket shutdown') >= 0 ||
                    msg.indexOf('ESHUTDOWN') >= 0)
                    msg += '\n' + _('Hint: the USB host is not connected or has not configured the gadget yet. Wait until the UDC state is "configured"; the boot-time auto-recover restarts the gadget once at boot when a USB link is present and the UDC gets stuck.');
                output.style.display = 'block';
                output.textContent = _('Failed (exit code %d): ').format(res.code) + msg;
                ui.addNotification(null,
                    E('p', _('Failed to send keystrokes: %s').format(msg || _('unknown error'))),
                    'error');
            }
        }

        function sendArgs(args) {
            if (!hidEnabled) {
                ui.addNotification(null,
                    E('p', _('HID is disabled. Enable it in the Configuration tab and restart the service.')),
                    'warning');
                return Promise.resolve();
            }
            if (hidNode == null) {
                ui.addNotification(null,
                    E('p', _('HID device %s not found. Make sure HID is enabled and the gadget is restarted.').format(DEV)),
                    'error');
                return Promise.resolve();
            }
            if (!hasTool) {
                ui.addNotification(null,
                    E('p', _('hid-typing is not installed.')), 'error');
                return Promise.resolve();
            }
            return fs.exec(TOOL, args).then(showResult).catch(function(e) {
                ui.addNotification(null,
                    E('p', _('Failed to run hid-typing: %s').format(e.message)), 'error');
            });
        }

        function sendText() {
            var text = textArea.value;
            if (!text) {
                ui.addNotification(null, E('p', _('Enter some text first.')), 'warning');
                return;
            }
            var delay = parseInt(delayInput.value, 10);
            if (isNaN(delay) || delay < 1)
                delay = 12;
            return sendArgs(['-d', DEV, '-D', String(delay), '-t', text]);
        }

        function sendKey(name) {
            var delay = parseInt(delayInput.value, 10);
            if (isNaN(delay) || delay < 1)
                delay = 12;
            return sendArgs(['-d', DEV, '-D', String(delay), '-k', name]);
        }

        function keyButton(label, name) {
            return E('button', {
                'class': 'cbi-button cbi-button-action',
                'style': 'margin: 0.2em;',
                'click': function() { sendKey(name); }
            }, label);
        }

        var statusRows = [
            E('tr', { 'class': 'tr' }, [
                E('td', { 'class': 'td left' }, E('strong', {}, _('HID function'))),
                E('td', { 'class': 'td left' },
                    hidEnabled
                        ? E('span', { 'style': 'color: green' }, '● ' + _('Enabled') + ' (' + hidType + ')')
                        : E('span', { 'style': 'color: red' }, '● ' + _('Disabled')))
            ]),
            E('tr', { 'class': 'tr' }, [
                E('td', { 'class': 'td left' }, E('strong', {}, _('UDC state'))),
                E('td', { 'class': 'td left', 'id': 'hid_udc_state' }, formatUdcState(udcInfo))
            ]),
            E('tr', { 'class': 'tr' }, [
                E('td', { 'class': 'td left' }, E('strong', {}, _('Auto-recover (boot)'))),
                E('td', { 'class': 'td left' },
                    autoRecover == '1'
                        ? E('span', { 'style': 'color: green' }, '● ' + _('Enabled'))
                        : E('span', { 'style': 'color: gray' }, '● ' + _('Disabled')))
            ]),
            E('tr', { 'class': 'tr' }, [
                E('td', { 'class': 'td left' }, E('strong', {}, _('Gadget device'))),
                E('td', { 'class': 'td left' },
                    hidNode != null
                        ? E('span', { 'style': 'color: green' }, '● ' + DEV)
                        : E('span', { 'style': 'color: red' }, '● ' + _('%s not present').format(DEV)))
            ]),
            E('tr', { 'class': 'tr' }, [
                E('td', { 'class': 'td left' }, E('strong', {}, _('hid-typing tool'))),
                E('td', { 'class': 'td left' },
                    hasTool
                        ? E('span', { 'style': 'color: green' }, '● ' + TOOL)
                        : E('span', { 'style': 'color: red' }, '● ' + _('Not installed')))
            ])
        ];

        poll.add(function() {
            return readUdcState(gadgetName).then(function(info) {
                var el = document.getElementById('hid_udc_state');
                if (el) {
                    el.innerHTML = '';
                    el.appendChild(formatUdcState(info));
                }
            });
        }, 3);

        var viewElements = [
            E('h2', {}, _('USB HID Keyboard')),
            E('div', { 'class': 'cbi-map-descr' },
                _('Type text or press keys on the connected USB host through the HID gadget keyboard. ') +
                _('Characters follow a US keyboard layout and are sent to whichever window has focus on the host.')),

            E('div', { 'class': 'cbi-section' }, [
                E('h3', {}, _('Status')),
                E('table', { 'class': 'table' }, statusRows)
            ]),

            E('div', { 'class': 'cbi-section' }, [
                E('h3', {}, _('Send Text')),
                E('div', { 'class': 'cbi-value' }, [
                    E('label', { 'class': 'cbi-value-title' }, _('Text')),
                    E('div', { 'class': 'cbi-value-field' }, textArea)
                ]),
                E('div', { 'class': 'cbi-value' }, [
                    E('label', { 'class': 'cbi-value-title' }, _('Key delay (ms)')),
                    E('div', { 'class': 'cbi-value-field' }, [
                        delayInput,
                        E('span', { 'class': 'cbi-value-description' },
                            _('Time between press and release of each key. Higher is slower but more reliable.'))
                    ])
                ]),
                E('div', { 'class': 'cbi-value' }, [
                    E('label', { 'class': 'cbi-value-title' }, ''),
                    E('div', { 'class': 'cbi-value-field' }, [
                        E('button', {
                            'class': 'cbi-button cbi-button-apply',
                            'click': sendText
                        }, _('Type Text'))
                    ])
                ]),
                output
            ]),

            E('div', { 'class': 'cbi-section' }, [
                E('h3', {}, _('Special Keys')),
                E('div', { 'class': 'cbi-value' }, [
                    E('div', { 'class': 'cbi-value-field', 'style': 'flex-wrap: wrap;' }, [
                        keyButton(_('Enter'), 'enter'),
                        keyButton(_('Tab'), 'tab'),
                        keyButton(_('Backspace'), 'backspace'),
                        keyButton(_('Esc'), 'esc'),
                        keyButton(_('Space'), 'space'),
                        keyButton('↑', 'up'),
                        keyButton('↓', 'down'),
                        keyButton('←', 'left'),
                        keyButton('→', 'right'),
                        keyButton(_('Home'), 'home'),
                        keyButton(_('End'), 'end'),
                        keyButton(_('Page Up'), 'pageup'),
                        keyButton(_('Page Down'), 'pagedown'),
                        E('button', {
                            'class': 'cbi-button cbi-button-reset',
                            'style': 'margin: 0.2em;',
                            'click': function() { sendArgs(['-d', DEV, '-r']); }
                        }, _('Release All Keys'))
                    ])
                ])
            ]),

            E('div', { 'class': 'cbi-section' }, [
                E('h3', {}, _('Command Line')),
                E('p', {}, [
                    _('The same functionality is available over SSH with '),
                    E('code', {}, 'hid-typing \'Hello\''),
                    ' / ',
                    E('code', {}, 'hid-typing -k enter')
                ])
            ])
        ];

        return E('div', { 'class': 'cbi-map' }, viewElements);
    },

    handleSaveApply: null,
    handleSave: null,
    handleReset: null
});
