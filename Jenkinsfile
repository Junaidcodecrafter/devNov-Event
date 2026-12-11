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

        stage('Trivy Security Scan') {
            steps {
                sh '''
                    set -eu
                    # Filesystem scan: app dependencies + Dockerfiles.
                    # No Docker needed, so it works with Minikube images.
                    # NOTE: trivy takes ONE target path per run, so scan
                    # each folder separately (two paths = "multiple
                    # targets cannot be specified" and the stage fails).
                    trivy fs --severity HIGH,CRITICAL --exit-code 0 ./server
                    trivy fs --severity HIGH,CRITICAL --exit-code 0 ./client
                    # Misconfig scan: Terraform + Kubernetes manifests.
                    trivy config --severity HIGH,CRITICAL --exit-code 0 ./terraform
                    trivy config --severity HIGH,CRITICAL --exit-code 0 ./kubernetes
                '''
            }
        }

        stage('SonarCloud Scan') {
            steps {
                // Token is a Jenkins "Secret text" credential with
                // ID sonarcloud-token - never put it in the repo.
                // sonar-scanner reads sonar-project.properties at
                // the repo root for project key + organization.
                withCredentials([string(credentialsId: 'sonarcloud-token', variable: 'SONAR_TOKEN')]) {
                    sh '''
                        set -eu
                        sonar-scanner -Dsonar.token=$SONAR_TOKEN
                    '''
                }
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
                    # Final check, retried: the app answered the wait
                    # loop a moment ago, but a single curl can still hit
                    # a pod/endpoint switch (HTTP 000, exit 7) and, under
                    # set -eu, kill the stage before Selenium ever runs.
                    # Retry a few times and never abort on this check
                    # alone - if the app is really down, Selenium will
                    # say so with a proper error.
                    for i in 1 2 3 4 5; do
                      code=$(curl -s -o /dev/null -w "%{http_code}" "$APP_URL" || echo "000")
                      echo "HTTP $code for $APP_URL (check $i/5)"
                      if [ "$code" = "200" ]; then break; fi
                      sleep 2
                    done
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
