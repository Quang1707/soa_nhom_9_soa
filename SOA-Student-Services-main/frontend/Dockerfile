FROM nginx:alpine
COPY index.html style.css app.js /usr/share/nginx/html/
COPY openapi/training.json /usr/share/nginx/html/openapi/training.json
COPY nginx.conf /etc/nginx/conf.d/default.conf
