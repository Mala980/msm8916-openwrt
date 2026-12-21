'use strict';
'require view';
'require fs';
'require ui';
'require uci';
'require poll';
'require network';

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
        note = ' (' + _('auto-recovering') + ')';
    }

    return E('span', { 'style': 'color: ' + color },
        '● ' + (info.udc ? info.udc + ': ' : '') + state + note);
}

return view.extend({
    load: function() {
        return uci.load('usbgadget').then(function() {
            var gadget = uci.get('usbgadget', 'usb', 'gadget_name') || 'g1';
            return Promise.all([
                L.resolveDefault(fs.list('/sys/class/udc'), []),
                network.getDevices(),
                readUdcState(gadget)
            ]).then(function(data) {
                return [ gadget, data[0], data[1], data[2] ];
            });
        });
    },

    render: function(data) {
        var gadget_name = data[0];
        var udc_devices = data[1];
        var net_devices = data[2];
        var udcInfo = data[3];
        var enabled = uci.get('usbgadget', 'usb', 'enabled');
        var manufacturer = uci.get('usbgadget', 'usb', 'manufacturer') || 'OpenWrt';
        
        // Obtener funciones habilitadas
        var functions = [];
        ['rndis', 'ecm', 'ncm', 'acm', 'ums', 'adb', 'hid'].forEach(function(func) {
            if (uci.get('usbgadget', func, 'enabled') == '1') {
                var desc = uci.get('usbgadget', func, 'description') || func.toUpperCase();
                functions.push(desc);
            }
        });

        // Buscar interfaces USB y crear elementos con puntitos de colores
        var usb_interface_elements = [];
        net_devices.forEach(function(dev) {
            var name = dev.getName();
            if (name && name.match(/^usb\d+$/)) {
                var isUp = dev.isUp();
                usb_interface_elements.push(
                    E('span', { 'style': 'margin-right: 10px;' }, [
                        E('span', { 'style': 'color:' + (isUp ? 'green' : 'red') }, '● '),
                        name
                    ])
                );
            }
        });

        // Construir array de filas de la tabla
        var tableRows = [
            E('tr', { 'class': 'tr' }, [
                E('td', { 'class': 'td left', 'width': '33%' }, E('strong', {}, _('Gadget Status'))),
                E('td', { 'class': 'td left', 'id': 'status_value' }, 
                    enabled == '1' ? 
                        E('span', { 'style': 'color:green' }, '● ' + _('Active (Device Mode)')) :
                        E('span', { 'style': 'color:red' }, '● ' + _('Disabled (Host Mode)'))
                )
            ]),
            
            E('tr', { 'class': 'tr' }, [
                E('td', { 'class': 'td left' }, E('strong', {}, _('Gadget Name'))),
                E('td', { 'class': 'td left' }, gadget_name)
            ]),
            
            E('tr', { 'class': 'tr' }, [
                E('td', { 'class': 'td left' }, E('strong', {}, _('Manufacturer'))),
                E('td', { 'class': 'td left' }, manufacturer)
            ]),
            
            E('tr', { 'class': 'tr' }, [
                E('td', { 'class': 'td left' }, E('strong', {}, _('Enabled Functions'))),
                E('td', { 'class': 'td left' }, 
                    functions.length > 0 ? functions.join(', ') : E('em', {}, _('None')))
            ])
        ];

        // Añadir fila UDC solo si hay dispositivos
        if (udc_devices.length > 0) {
            tableRows.push(E('tr', { 'class': 'tr' }, [
                E('td', { 'class': 'td left' }, E('strong', {}, _('USB Controller'))),
                E('td', { 'class': 'td left' }, udc_devices.map(function(d) { return d.name; }).join(', '))
            ]));
        }

        tableRows.push(E('tr', { 'class': 'tr' }, [
            E('td', { 'class': 'td left' }, E('strong', {}, _('UDC State'))),
            E('td', { 'class': 'td left', 'id': 'udc_state_value' }, formatUdcState(udcInfo))
        ]));

        // Añadir interfaces de red USB con puntitos
        if (usb_interface_elements.length > 0) {
            tableRows.push(E('tr', { 'class': 'tr' }, [
                E('td', { 'class': 'td left' }, E('strong', {}, _('Network Interfaces'))),
                E('td', { 'class': 'td left', 'id': 'usb_interfaces' }, usb_interface_elements)
            ]));
        }

        var viewElements = [
            E('h2', {}, _('USB Gadget Status')),
            E('div', { 'class': 'cbi-map-descr' }, 
                _('View current USB gadget configuration and status')),
            
            E('div', { 'class': 'cbi-section' }, [
                E('h3', {}, _('Current Status')),
                E('table', { 'class': 'table' }, tableRows)
            ]),
            
            // Botón alineado a la derecha
            E('div', { 'class': 'cbi-section' }, [
                E('div', { 'class': 'cbi-section-node' }, [
                    E('div', { 'class': 'cbi-value' }, [
                        E('div', { 'class': 'cbi-value-field', 'style': 'text-align: right;' }, [
                            E('button', {
                                'class': 'cbi-button cbi-button-apply',
                                'click': function() {
                                    ui.showModal(_('Restarting service...'), [
                                        E('p', { 'class': 'spinning' }, _('Please wait...'))
                                    ]);
                                    
                                    fs.exec('/etc/init.d/usb-gadget', ['restart'])
                                        .then(function() {
                                            ui.hideModal();
                                            ui.addNotification(null, 
                                                E('p', _('USB Gadget service restarted successfully')), 
                                                'info');
                                        })
                                        .catch(function(e) {
                                            ui.hideModal();
                                            ui.addNotification(null, 
                                                E('p', _('Failed to restart: %s').format(e.message)), 
                                                'error');
                                        });
                                }
                            }, _('Restart Service'))
                        ])
                    ])
                ])
            ])
        ];

        var view = E('div', { 'class': 'cbi-map' }, viewElements);

        // Polling cada 5 segundos
        poll.add(function() {
            return Promise.all([
                uci.load('usbgadget'),
                network.getDevices(),
                readUdcState(gadget_name)
            ]).then(function(pollData) {
                var newEnabled = uci.get('usbgadget', 'usb', 'enabled');
                var statusEl = document.getElementById('status_value');
                if (statusEl) {
                    statusEl.innerHTML = '';
                    statusEl.appendChild(
                        newEnabled == '1' ?
                            E('span', { 'style': 'color:green' }, '● ' + _('Active (Device Mode)')) :
                            E('span', { 'style': 'color:red' }, '● ' + _('Disabled (Host Mode)'))
                    );
                }

                var udcStateEl = document.getElementById('udc_state_value');
                if (udcStateEl) {
                    udcStateEl.innerHTML = '';
                    udcStateEl.appendChild(formatUdcState(pollData[2]));
                }

                // Actualizar interfaces USB con puntitos
                var ifacesEl = document.getElementById('usb_interfaces');
                if (ifacesEl) {
                    var newDevices = pollData[1];
                    var newUsbElements = [];
                    newDevices.forEach(function(dev) {
                        var name = dev.getName();
                        if (name && name.match(/^usb\d+$/)) {
                            var isUp = dev.isUp();
                            newUsbElements.push(
                                E('span', { 'style': 'margin-right: 10px;' }, [
                                    E('span', { 'style': 'color:' + (isUp ? 'green' : 'red') }, '● '),
                                    name
                                ])
                            );
                        }
                    });
                    
                    ifacesEl.innerHTML = '';
                    if (newUsbElements.length > 0) {
                        newUsbElements.forEach(function(el) {
                            ifacesEl.appendChild(el);
                        });
                    } else {
                        ifacesEl.appendChild(E('em', {}, _('None')));
                    }
                }
            });
        }, 5);

        return view;
    },

    handleSaveApply: null,
    handleSave: null,
    handleReset: null
});
