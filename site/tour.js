const panels = document.querySelectorAll('.tools details');
const preview = document.querySelector('.preview');
const image = preview.querySelector('img');
const motion = matchMedia('(prefers-reduced-motion: no-preference)');

for (const panel of panels) {
  panel.addEventListener('toggle', () => {
    if (!panel.open) return;
    for (const other of panels) {
      if (other !== panel) other.open = false;
    }
    preview.href = image.src = panel.dataset.image;
    image.alt = panel.querySelector('summary').textContent + ' in Clenvra';
    if (motion.matches) {
      image.animate([{ opacity: .65, transform: 'translateY(6px)' }, { opacity: 1, transform: 'none' }],
        { duration: 270, easing: 'ease-out' });
    }
  });
}
