var TssWidgets = (function () {
  'use strict';

  var loadingPromise = null;

  var TSS_TABS = {
    synonyms: 'altNamesTab',
    hierarchy: 'hierarchyTab',
    crossref: 'crossRefTab',
    ontology: 'terminologyInfoTab',
    graphview: 'graphViewTab',
    depiction: 'termDepictionTab',
    entityinfo: 'entityInfoTab',
    entityrelations: 'entityRelationTab'
  };

  function splitList(value) {
    if (!value) {
      return [];
    }

    return value.split(',').map(function (item) {
      return item.trim();
    }).filter(function (item) {
      return item.length > 0;
    });
  }

  function parseTabNames(value) {
    if (!value) {
      return {};
    }

    try {
      var names = JSON.parse(value);
      return names && typeof names === 'object' ? names : {};
    } catch (error) {
      return {};
    }
  }

  function interpolate(template, context) {
    var ontologyId = context.ontologyId;
    var values = {
      ontology_id: ontologyId,
      ontologyId: ontologyId,
      ontology_code: ontologyId === undefined || ontologyId === null ? ontologyId : String(ontologyId).toUpperCase(),
      iri: context.iri,
      entity_type: context.entityType,
      entityType: context.entityType
    };

    return template.replace(/\{(\w+)\}/g, function (match, key) {
      var value = values[key];
      return value === undefined || value === null ? match : String(value);
    });
  }

  // Builds the widget's tab options: one flag per tab plus the translated names.
  function tabOptions(cfg) {
    var options = {};
    var enabled = cfg.tabs;

    Object.keys(TSS_TABS).forEach(function (tab) {
      options[TSS_TABS[tab]] = enabled.indexOf(tab) !== -1;
    });

    options.tabNames = {};
    enabled.forEach(function (tab) {
      var name = cfg.tabNames[tab];

      if (typeof name !== 'string' || name.length === 0) {
        return;
      }

      options.tabNames[tab] = name.indexOf('{') === -1 ? name : function (context) {
        return interpolate(name, context || {});
      };
    });

    return options;
  }

  function config() {
    var meta = document.querySelector('meta[name="tss-widgets-config"]');

    if (!meta) {
      return null;
    }

    var api = meta.getAttribute('data-api');
    var runtimeUrl = meta.getAttribute('data-runtime-url');

    if (!api || !runtimeUrl) {
      return null;
    }

    return {
      api: api,
      ontologyId: meta.getAttribute('data-ontology-id') || 'edam',
      entityType: meta.getAttribute('data-entity-type') || 'term',
      useLegacy: meta.getAttribute('data-use-legacy') !== 'false',
      ontologyUrl: meta.getAttribute('data-ontology-url'),
      parameter: meta.getAttribute('data-parameter') || '',
      runtimeUrl: runtimeUrl,
      showTypeDot: false,
      showEntityLinkIcon: true,
      cssUrl: meta.getAttribute('data-css-url'),
      tabs: splitList(meta.getAttribute('data-tabs')),
      tabNames: parseTabNames(meta.getAttribute('data-tab-names')),
      labels: {
        dialog: meta.getAttribute('data-dialog-label'),
        loading: meta.getAttribute('data-loading-label'),
        error: meta.getAttribute('data-error-label'),
        open: meta.getAttribute('data-open-label'),
        close: meta.getAttribute('data-close-label')
      }
    };
  }

  function widgetsAvailable() {
    var widgets = window.ts4nfdiWidgets;
    return widgets && typeof widgets.createMetadata === 'function' && typeof widgets.createAutocomplete === 'function';
  }

  function ensureLoaded(cfg) {
    if (cfg.cssUrl && !document.querySelector('link[data-tss-widgets]')) {
      var stylesheet = document.createElement('link');
      stylesheet.rel = 'stylesheet';
      stylesheet.href = cfg.cssUrl;
      stylesheet.setAttribute('data-tss-widgets', '');
      document.head.appendChild(stylesheet);
    }

    if (widgetsAvailable()) {
      return Promise.resolve();
    }

    if (loadingPromise) {
      return loadingPromise;
    }

    loadingPromise = new Promise(function (resolve, reject) {
      var script = document.createElement('script');
      script.src = cfg.runtimeUrl;
      script.async = true;
      script.onload = function () {
        if (widgetsAvailable()) {
          resolve();
        } else {
          loadingPromise = null;
          script.remove();
          reject(new Error('TSS widgets failed to initialise'));
        }
      };
      script.onerror = function () {
        loadingPromise = null;
        script.remove();
        reject(new Error('TSS widgets failed to load'));
      };
      document.head.appendChild(script);
    });

    return loadingPromise;
  }

  return { config: config, ensureLoaded: ensureLoaded, tabOptions: tabOptions };
})();

(function () {
  'use strict';

  var SHOW_DELAY = 220;
  var HIDE_DELAY = 180;

  var popover = null;
  var widgetContainer = null;
  var activeTrigger = null;
  var suppressedTrigger = null;
  var renderedIri = null;
  var showTimer = null;
  var hideTimer = null;
  var resizeObserver = null;
  var renderToken = 0;
  var strings = {
    dialog: 'Term details',
    loading: 'Loading term details…',
    error: 'Term details are currently unavailable.',
    open: 'Open term',
    close: 'Close term details'
  };

  function showLoading(content) {
    content.innerHTML = '';

    var message = document.createElement('p');
    message.className = 'text-muted';
    message.textContent = strings.loading;
    content.appendChild(message);
  }

  function showFallback(content, iri) {
    content.innerHTML = '';

    var fallback = document.createElement('div');
    fallback.className = 'tss-entity-info-fallback';

    var message = document.createElement('p');
    message.className = 'text-muted';
    message.textContent = strings.error;

    var linkWrapper = document.createElement('p');
    var link = document.createElement('a');
    link.href = iri;
    link.target = '_blank';
    link.rel = 'noopener';
    link.textContent = strings.open;
    linkWrapper.appendChild(link);

    fallback.appendChild(message);
    fallback.appendChild(linkWrapper);
    content.appendChild(fallback);
  }

  function getPopover() {
    if (popover && document.body.contains(popover)) {
      return popover;
    }

    popover = document.createElement('div');
    popover.id = 'tss-entity-info-popover';
    popover.className = 'tss-entity-info-popover';
    popover.setAttribute('role', 'dialog');
    popover.setAttribute('aria-label', strings.dialog);

    var closeButton = document.createElement('button');
    closeButton.type = 'button';
    closeButton.className = 'tss-entity-info-close';
    closeButton.setAttribute('aria-label', strings.close);
    closeButton.innerHTML = '&times;';

    var content = document.createElement('div');
    content.className = 'tss-entity-info-content';
    showLoading(content);

    popover.appendChild(closeButton);
    popover.appendChild(content);

    popover.addEventListener('mouseenter', cancelHide);
    popover.addEventListener('mouseleave', scheduleHide);
    closeButton.addEventListener('click', function () {
      hideNow(true);
    });

    if (typeof ResizeObserver !== 'undefined') {
      resizeObserver = new ResizeObserver(function () {
        if (activeTrigger) {
          position(activeTrigger);
        }
      });
      resizeObserver.observe(popover);
    }

    document.body.appendChild(popover);
    return popover;
  }

  function position(trigger) {
    var element = getPopover();
    var rect = trigger.getBoundingClientRect();
    var margin = 12;
    var width = Math.min(420, window.innerWidth - margin * 2);

    element.style.width = width + 'px';
    element.style.display = 'block';

    var height = element.offsetHeight;
    var left = Math.min(Math.max(margin, rect.left), window.innerWidth - width - margin);
    var top = rect.bottom + 8;

    if (top + height > window.innerHeight - margin) {
      top = Math.max(margin, Math.min(rect.top - height - 8, window.innerHeight - height - margin));
    }

    element.style.left = Math.round(left) + 'px';
    element.style.top = Math.round(top) + 'px';
  }

  function buildMetadataOptions(cfg, iri, ontologyId) {
    var options = {
      api: cfg.api,
      iri: iri,
      ontologyId: ontologyId,
      entityType: cfg.entityType,
      useLegacy: cfg.useLegacy,
      parameter: cfg.parameter,
      termLink: '',
      copyButton: 'right',
      className: 'ts4nfdi-metadata-style',
      onNavigateToEntity: function (entityOntologyId, entityType, entity) {
        var target = entity && entity.iri ? entity.iri : iri;
        window.open(target, '_blank', 'noopener');
      },
      onNavigateToOntology: function (targetOntologyId) {
        if (!targetOntologyId) {
          return;
        }
        var base = cfg.ontologyUrl || 'https://www.ebi.ac.uk/ols4/ontologies/';
        window.open(base.replace(/\/?$/, '/') + encodeURIComponent(targetOntologyId), '_blank', 'noopener');
      }
    };

    var tabs = TssWidgets.tabOptions(cfg);
    Object.keys(tabs).forEach(function (key) {
      options[key] = tabs[key];
    });

    return options;
  }

  function render(trigger, cfg) {
    var iri = trigger.getAttribute('data-tss-iri');

    if (!iri) {
      return;
    }

    var ontologyId = trigger.getAttribute('data-tss-ontology-id') || cfg.ontologyId;

    var element = getPopover();

    if (renderedIri === iri && widgetContainer) {
      return;
    }

    renderedIri = iri;
    var token = ++renderToken;

    var content = element.querySelector('.tss-entity-info-content');
    showLoading(content);
    widgetContainer = null;

    TssWidgets.ensureLoaded(cfg).then(function () {
      if (token !== renderToken || !document.body.contains(content)) {
        return;
      }

      widgetContainer = document.createElement('div');
      widgetContainer.className = 'tss-entity-info-widget';
      content.innerHTML = '';
      content.appendChild(widgetContainer);

      window.ts4nfdiWidgets.createMetadata(
        buildMetadataOptions(cfg, iri, ontologyId),
        widgetContainer
      );

      if (activeTrigger === trigger) {
        position(trigger);
      }

      window.setTimeout(function () {
        // Some IRIs are not resolvable by the configured API; the widget then stays loading forever.
        if (!widgetContainer || token !== renderToken || activeTrigger !== trigger) {
          return;
        }

        if (widgetContainer.querySelector('a[href], [data-testid="metadata"], [data-testid="description"]')) {
          return;
        }

        showFallback(content, iri);
        widgetContainer = null;
      }, 6000);
    }).catch(function () {
      if (token !== renderToken || !document.body.contains(content)) {
        return;
      }

      widgetContainer = null;
      showFallback(content, iri);
    });
  }

  function cancelShow() {
    if (showTimer) {
      clearTimeout(showTimer);
      showTimer = null;
    }
  }

  function cancelHide() {
    if (hideTimer) {
      clearTimeout(hideTimer);
      hideTimer = null;
    }
  }

  function showNow(trigger) {
    var cfg = TssWidgets.config();

    if (!cfg) {
      return;
    }

    Object.keys(strings).forEach(function (key) {
      if (cfg.labels[key]) strings[key] = cfg.labels[key];
    });

    cancelShow();
    cancelHide();
    activeTrigger = trigger;
    position(trigger);
    render(trigger, cfg);
  }

  function scheduleShow(trigger) {
    // Do not immediately re-open after Escape/close while the pointer is still over the trigger.
    if (trigger === suppressedTrigger) {
      return;
    }

    cancelShow();
    cancelHide();
    showTimer = setTimeout(function () {
      showNow(trigger);
    }, SHOW_DELAY);
  }

  function hideNow(suppressHover) {
    cancelShow();
    cancelHide();
    renderToken++;

    if (suppressHover) {
      suppressedTrigger = activeTrigger;
    }

    activeTrigger = null;
    renderedIri = null;

    if (popover) {
      popover.style.display = 'none';
    }
  }

  function scheduleHide() {
    cancelHide();
    hideTimer = setTimeout(hideNow, HIDE_DELAY);
  }

  function closestTrigger(node) {
    return node && node.closest ? node.closest('[data-tss-entity-info]') : null;
  }

  document.addEventListener('mouseover', function (event) {
    var trigger = closestTrigger(event.target);

    if (!trigger || trigger.contains(event.relatedTarget)) {
      return;
    }

    scheduleShow(trigger);
  });

  document.addEventListener('mouseout', function (event) {
    var trigger = closestTrigger(event.target);

    if (!trigger || trigger.contains(event.relatedTarget)) {
      return;
    }

    if (popover && popover.contains(event.relatedTarget)) {
      return;
    }

    if (trigger === suppressedTrigger) {
      suppressedTrigger = null;
    }

    scheduleHide();
  });

  document.addEventListener('focusin', function (event) {
    var trigger = closestTrigger(event.target);

    if (trigger) {
      showNow(trigger);
    }
  });

  document.addEventListener('focusout', function (event) {
    if (!popover || popover.style.display === 'none') {
      return;
    }

    if (popover.contains(event.relatedTarget)) {
      return;
    }

    // Re-rendering a widget can remove the focused node (e.g. when expanding a
    // hierarchy node), in which case relatedTarget is null even though the
    // click happened inside the popover.
    if (popover.contains(event.target) && !event.relatedTarget) {
      return;
    }

    scheduleHide();
  });

  document.addEventListener('keydown', function (event) {
    if (event.key === 'Escape' || event.keyCode === 27) {
      hideNow(true);
    }
  });

  document.addEventListener('click', function (event) {
    if (!popover || popover.style.display === 'none') {
      return;
    }

    if (popover.contains(event.target) || closestTrigger(event.target)) {
      return;
    }

    hideNow(true);
  });

  window.addEventListener('scroll', function () {
    if (activeTrigger) {
      position(activeTrigger);
    }
  }, true);

  window.addEventListener('resize', function () {
    if (activeTrigger) {
      position(activeTrigger);
    }
  });

  document.addEventListener('turbolinks:before-cache', function () {
    hideNow();
    suppressedTrigger = null;
    if (resizeObserver) {
      resizeObserver.disconnect();
      resizeObserver = null;
    }
    if (popover && popover.parentNode) {
      popover.parentNode.removeChild(popover);
    }
    popover = null;
    widgetContainer = null;
  });
})();
