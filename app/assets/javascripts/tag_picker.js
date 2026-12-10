(function () {
    'use strict';

    function init(element, cfg) {
        var picker = $(element);
        if (picker.data('tagPickerCleanup')) return;

        var fields = picker.closest('.tss-tag-fields');
        var field = picker.parent();
        var form = fields.closest('form');
        var settings = element.dataset;
        var isKeywordPicker = settings.mode === 'keyword';
        var widget = picker.find('[data-role="tag-picker-widget"]')[0];
        var status = picker.find('[data-role="tag-picker-status"]');
        var requests = new Set();
        var active = true;

        function findTarget(role, field) {
            return fields.find('[data-role="' + role + '"]').filter(function () {
                return this.dataset.prefix === settings.model + '[' + field + ']' && !$(this).closest('.hidden').length;
            });
        }

        var keywords = findTarget('multi-input', 'keywords');
        var targets = {
            topic: findTarget('autocompleter-group', 'scientific_topic_uris'),
            operation: findTarget('autocompleter-group', 'operation_uris')
        };
        function updateKeywordLabel() {
            var item = $(this).closest('.multiple-list-item');
            var label = item.children('.tss-keyword-label');
            if (!label.length) label = $('<span class="tss-keyword-label">').prependTo(item);
            label.text(this.value);
            item.toggleClass('tss-keyword-empty', !this.value.trim());
        }

        function addKeyword(label) {
            if (!keywords.length) return settings.noDestination;

            var inputs = keywords.find('[data-role="multi-input-list"] .multiple-input');
            if (inputs.filter(function () { return this.value.trim() === label; }).length) return settings.duplicate;

            var blank = inputs.filter(function () { return !this.value.trim(); }).first();
            var input = blank.length ? blank.val(label) : MultipleInputs.addItem(keywords, label);
            input.trigger('change');
            return settings.keywordAdded;
        }

        function recordSelection(term) {
            var label = term.label.trim();
            if (!term.iri) {
                if (isKeywordPicker) status.text(addKeyword(label));
                return;
            }

            status.text(settings.checking);
            var request = $.ajax({
                url: settings.url,
                data: { uri: term.iri },
                dataType: 'json',
                timeout: 5000
            });
            requests.add(request);

            request.done(function (destination) {
                if (!active || !element.isConnected) return;
                var target = targets[destination.kind];
                if (!isKeywordPicker && destination.kind !== settings.mode) {
                    status.text(settings.noDestination);
                    return;
                }
                if (!target || !target.length) {
                    status.text(addKeyword(label));
                    return;
                }

                var item = { uri: term.iri, preferred_label: destination.preferred_label };
                var added = Autocompleters.addItem(target.find('[data-role="autocompleter-list"]'),
                    target.data('template'), item, target.data('prefix'), term.iri);
                status.text(added ? settings[destination.kind + 'Added'] : settings.duplicate);
            }).fail(function (xhr, error) {
                if (active && element.isConnected && error !== 'abort') status.text(settings.lookupFailed);
            }).always(function () {
                requests.delete(request);
            });
        }

        function keepFormWhileChecking(event) {
            if (requests.size) {
                event.preventDefault();
                event.stopImmediatePropagation();
                status.text(settings.checking);
            }
        }

        // The JS wrapper does not forward the combobox's ARIA props.
        var labelObserver = new MutationObserver(function () {
            var input = widget.querySelector('input[role="combobox"]');
            if (!input) return;
            var labelId = settings.inputId + '_label';
            document.getElementById(labelId).htmlFor = input.id;
            input.setAttribute('aria-labelledby', labelId);
            if (isKeywordPicker) {
                var descriptions = input.getAttribute('aria-describedby');
                input.setAttribute('aria-describedby', [descriptions, settings.inputId + '_hint'].filter(Boolean).join(' '));
                keywords.find('.multiple-input').each(updateKeywordLabel);
                keywords.on('change.tagPicker', '.multiple-input', updateKeywordLabel);
            }
            field.addClass('tss-tag-field-active');
            labelObserver.disconnect();
        });

        picker.data('tagPickerCleanup', function () {
            active = false;
            form[0].removeEventListener('submit', keepFormWhileChecking, true);
            labelObserver.disconnect();
            requests.forEach(function (request) { request.abort(); });
            widget.replaceWith(widget.cloneNode(false));
            status.text('');
            field.removeClass('tss-tag-field-active');
            if (isKeywordPicker) keywords.off('.tagPicker');
            picker.prop('hidden', true);
            picker.removeData('tagPickerCleanup');
        });

        form[0].addEventListener('submit', keepFormWhileChecking, true);
        TssWidgets.ensureLoaded(cfg).then(function () {
            if (!active || !element.isConnected) return;

            labelObserver.observe(widget, { childList: true, subtree: true });
            window.ts4nfdiWidgets.createAutocomplete({
                api: cfg.api,
                className: 'ts4nfdi-autocomplete-style',
                parameter: settings.parameters,
                useLegacy: cfg.useLegacy,
                placeholder: settings.placeholder,
                singleSelection: true,
                hasShortSelectedLabel: true,
                showApiSource: false,
                showTypeDot: cfg.showTypeDot,
                showEntityLinkIcon: cfg.showEntityLinkIcon,
                allowCustomTerms: isKeywordPicker,
                selectionChangedEvent: function (selected) {
                    var term = selected[0];
                    if (!active || !element.isConnected || !term || !term.label || !term.label.trim()) return;

                    recordSelection(term);
                    // The widget has no reset method; use its own clear-selection control.
                    var clear = widget.querySelector('[data-test-subj="comboBoxClearButton"]');
                    if (clear) clear.click();
                }
            }, widget);
            picker.prop('hidden', false);
        }).catch(function () {
            if (!active || !element.isConnected) return;
            picker.prop('hidden', false);
            status.text(settings.unavailable);
        });
    }

    document.addEventListener('turbolinks:load', function () {
        var cfg = TssWidgets.config();
        if (cfg) $('[data-role="tag-picker"]').each(function () { init(this, cfg); });
    });

    document.addEventListener('turbolinks:before-cache', function () {
        $('[data-role="tag-picker"]').each(function () {
            var cleanup = $(this).data('tagPickerCleanup');
            if (cleanup) cleanup();
        });
    });
})();
