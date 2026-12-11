pipeline {
    agent any
    environment {
        PATH = "/usr/local/bin:/usr/bin:/bin:${env.PATH}"
        MINIKUBE_HOME = "/home/ubuntu"
    }
    stages {
        stage('Checkout Code') {
            steps {
                checkout scm
            }
        }

        stage('Build Images in Minikube') {
            steps {
                sh '''
                    set -eu
                    minikube image build -t devnov-api:latest ./server
                    minikube image build -t devnov-frontend:latest ./client
                '''
            }
        }

        stage('Deploy to Kubernetes') {
            steps {
                sh '''
                    set -eu
                    export KUBECONFIG=/var/lib/jenkins/.kube/config
                    kubectl apply -f kubernetes/devnov.yaml
                    kubectl rollout restart deployment/devnov-api
                    kubectl rollout restart deployment/devnov-frontend
                    kubectl rollout status deployment/devnov-api
                    kubectl rollout status deployment/devnov-frontend
                '''
            }
        }

        stage('Run Selenium Tests') {
            steps {
                sh '''
                    set -eu
                    export KUBECONFIG=/var/lib/jenkins/.kube/config
                    # minikube service --url fails when run as the jenkins
                    # user (its kubeconfig/context lives under /home/ubuntu).
                    # With the Docker driver, the NodePort is NOT published
                    # on the EC2 public IP (13.61.35.35:30080 refuses),
                    # it lives on the Minikube IP: http://192.168.49.2:30080
                    # Use minikube ip so Selenium, running on the EC2, can
                    # reach it. For a PC browser, use kubectl port-forward
                    # (see notes) to expose it on 13.61.35.35:30080.
                    APP_URL=$(minikube service devnov-frontend --url 2>/dev/null || echo "http://$(minikube ip):30080")
                    echo "Testing $APP_URL"
                    export APP_URL
                    # Rollout status can return before nginx inside the
                    # new frontend pod is actually answering, so a single
                    # curl here used to fail with HTTP 000 and abort the
                    # stage under set -eu before Selenium ever ran.
                    # Wait up to 60s for a real HTTP 200 first.
                    for i in $(seq 1 30); do
                      if curl -sf -o /dev/null "$APP_URL"; then
                        echo "App is up after ${i}x2s"
                        break
                      fi
                      echo "Waiting for $APP_URL (attempt $i/30)..."
                      sleep 2
                    done
                    curl -s -o /dev/null -w "HTTP %{http_code} for $APP_URL\\n" "$APP_URL"
                    python3 tests/test_app.py
                '''
            }
        }
    }
    post {
        always {
            cleanWs()
        }
    }
}
