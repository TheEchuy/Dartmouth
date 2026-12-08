(function () {
  'use strict';

  /* ===== Бургер-меню ===== */
  function initBurger() {
    var burger = document.getElementById('navbar-burger');
    var center = document.getElementById('navbar-center');
    if (!burger || !center) return;

    burger.addEventListener('click', function () {
      var open = center.classList.toggle('navbar__center--open');
      burger.classList.toggle('navbar__burger--open', open);
      burger.setAttribute('aria-expanded', open ? 'true' : 'false');
    });

    // Закрыть меню при клике на ссылку
    center.querySelectorAll('a').forEach(function (link) {
      link.addEventListener('click', function () {
        center.classList.remove('navbar__center--open');
        burger.classList.remove('navbar__burger--open');
        burger.setAttribute('aria-expanded', 'false');
      });
    });
  }

  /* ===== Слайдеры ===== */
  function initSlider(root) {
    var slides = root.querySelectorAll('[data-slide]');
    var bullets = root.querySelectorAll('[data-bullet]');
    var prev = root.querySelector('[data-prev]');
    var next = root.querySelector('[data-next]');
    if (!slides.length) return;

    var active = 0;

    function show(index) {
      active = (index + slides.length) % slides.length;
      slides.forEach(function (slide, i) {
        slide.style.display = i === active ? 'block' : 'none';
      });
      bullets.forEach(function (bullet, i) {
        bullet.classList.toggle('projects-slider__bullet--active', i === active);
        bullet.classList.toggle('label-slider__bullet--active', i === active);
      });
    }

    if (prev) prev.addEventListener('click', function () { show(active - 1); });
    if (next) next.addEventListener('click', function () { show(active + 1); });
    bullets.forEach(function (bullet, i) {
      bullet.addEventListener('click', function () { show(i); });
    });

    show(0);
  }

  document.querySelectorAll('[data-slider]').forEach(initSlider);

  /* ===== Hover-карточки (лейбл) ===== */
  function initHoverCards() {
    document.querySelectorAll('[data-hover-card]').forEach(function (card) {
      var hide = card.querySelector('[data-hover-hide]');
      if (!hide) return;

      card.addEventListener('mouseenter', function () {
        hide.style.display = 'block';
      });
      card.addEventListener('mouseleave', function () {
        hide.style.display = 'none';
      });
    });
  }

  /* ===== Имитация отправки формы ===== */
  function initContactForm() {
    var form = document.getElementById('contact-form');
    if (!form) return;

    form.addEventListener('submit', function (e) {
      e.preventDefault();
      var success = document.getElementById('contact-success');
      if (success) {
        form.style.display = 'none';
        success.style.display = 'block';
      }
    });
  }

  /* ===== Инициализация ===== */
  document.addEventListener('DOMContentLoaded', function () {
    initBurger();
    initHoverCards();
    initContactForm();
  });
})();