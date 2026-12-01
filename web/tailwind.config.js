/** @type {import('tailwindcss').Config} */
export default {
  content: ['./index.html', './src/**/*.{ts,tsx}'],
  theme: {
    extend: {
      fontFamily: {
        display: ['Rubik', 'Exo 2', 'system-ui', 'sans-serif'],
        body: ['Exo 2', 'system-ui', 'sans-serif'],
      },
      colors: { ink: { 950: '#05060a', 900: '#0a0c14', 800: '#10131f', 700: '#181c2c' } },
    },
  },
  plugins: [],
}
