/** @type {import('tailwindcss').Config} */
module.exports = {
  content: [
    "./web/*.html",
    "./web/*.js"
  ],
  theme: {
    extend: {
      colors: {
        'nutri-green': '#4f8a2b',
        'nutri-dark': '#3f7221',
        'nutri-brown': '#936C38',
        'nutri-light': '#eef6e7'
      }
    }
  },
  plugins: []
};
