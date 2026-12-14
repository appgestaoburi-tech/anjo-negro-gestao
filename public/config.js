// Configuração da landing page.
//
// Com o Firebase Hosting publicando esta pasta e o rewrite de /api
// para a Cloud Function (ver firebase.json), o valor abaixo funciona
// sem alteração. Se a página for hospedada em outro lugar, troque pela
// URL pública da função, por exemplo:
//   apiBaseUrl: 'https://api-xxxxxxxxxx-rj.a.run.app'
window.ANJO_NEGRO_CONFIG = {
  apiBaseUrl: '/api',
};
