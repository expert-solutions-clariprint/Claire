// Small progressive enhancement: reveal sections on scroll.
(() => {
  const sections = document.querySelectorAll('.section');
  if (!('IntersectionObserver' in window) || !sections.length) return;
  sections.forEach((section) => {
    section.style.opacity = '0';
    section.style.transform = 'translateY(10px)';
    section.style.transition = 'opacity .45s ease, transform .45s ease';
  });
  const observer = new IntersectionObserver((entries) => {
    for (const entry of entries) {
      if (!entry.isIntersecting) continue;
      entry.target.style.opacity = '1';
      entry.target.style.transform = 'none';
      observer.unobserve(entry.target);
    }
  }, { threshold: 0.08 });
  sections.forEach((section) => observer.observe(section));
})();
