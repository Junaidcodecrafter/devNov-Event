# DevNov-Event — Jenkins pipeline for the kubeadm master-worker cluster.
# In simple words: Jenkins (on the master EC2) builds the two Docker
# images, pushes them to Docker Hub, scans them, deploys them to the
# real Kubernetes cluster, then runs the Selenium test against the
# app on the worker node. No Minikube anywhere in this file.
pipeline {
    agent any
    environment {
        PATH = "/usr/local/bin:/usr/bin:/bin:${env.PATH}"
    }
    stages {
        stage('Checkout Code') {
            steps {
                checkout scm
            }
        }

        stage('Build Images') {
            steps {
                sh '''
                    set -eu
                    # Plain docker build, on the master EC2. The images
                    # are pushed to Docker Hub in the next stage, and
                    # the worker node pulls them from there — nothing
                    # is built or stored inside a local cluster any more.
                    docker build -t junaidmehmood1/devnov-api:latest ./server
                    docker build -t junaidmehmood1/devnov-frontend:latest ./client
                '''
            }
        }

        stage('Push Images') {
            steps {
                // Junaid must add his Docker Hub login in Jenkins as a
                // "Username with password" credential with ID dockerhub
                // (Jenkins home -> Manage Jenkins -> Credentials).
                // The worker node can only pull the images if they are
                // on Docker Hub, so this stage must pass before deploy.
                withCredentials([usernamePassword(credentialsId: 'dockerhub', usernameVariable: 'DOCKERHUB_USR', passwordVariable: 'DOCKERHUB_PSW')]) {
                    sh '''
                        set -eu
                        echo $DOCKERHUB_PSW | docker login -u $DOCKERHUB_USR --password-stdin
                        docker push junaidmehmood1/devnov-api:latest
                        docker push junaidmehmood1/devnov-frontend:latest
                    '''
                }
            }
        }

        stage('Trivy Security Scan') {
            steps {
                sh '''
                    set -eu
                    # Guard: Trivy must be installed on the master EC2 by
                    # Ansible (ansible/playbook.yml installs it). If
                    # it is missing, fail here with a clear message
                    # instead of a confusing "command not found".
                    command -v trivy >/dev/null 2>&1 || { echo "ERROR: trivy is not installed on this EC2. Run the Ansible playbook first (ansible/playbook.yml installs Trivy)."; exit 1; }
                    # Filesystem scan: app dependencies + Dockerfiles.
                    # This scans the source folders on disk, before the
                    # images are deployed — it does not need a running
                    # cluster or a local image store.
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
                        # Guard: sonar-scanner must be installed on
                        # the EC2 by Ansible (ansible/playbook.yml
                        # installs it). Fail clearly if it is missing.
                        command -v sonar-scanner >/dev/null 2>&1 || { echo "ERROR: sonar-scanner is not installed on this EC2. Run the Ansible playbook first (ansible/playbook.yml installs sonar-scanner)."; exit 1; }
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
                    # The repo file kubernetes/devnov.yaml must be
                    # REPLACED by kubernetes/devnov-kubeadm.yaml (see
                    # files/MASTER_WORKER_MIGRATION.md). The old file
                    # uses imagePullPolicy: Never and Minikube-local
                    # images, which cannot work on a real cluster —
                    # the worker pulls the images from Docker Hub now.
                    kubectl apply -f kubernetes/devnov.yaml
                    kubectl rollout restart deployment/devnov-api
                    kubectl rollout restart deployment/devnov-frontend
                    kubectl rollout status deployment/devnov-api
                    kubectl rollout status deployment/devnov-frontend
                    # Readiness waits: rollout status can return
                    # before the pods are actually ready to serve,
                    # so wait until the pods report Ready (2 min max).
                    # These labels must match kubernetes/devnov-kubeadm.yaml
                    # (app: devnov-api / app: devnov-frontend on the
                    # Deployment selector, template and pods).
                    kubectl wait --for=condition=ready pod -l app=devnov-api --timeout=120s
                    kubectl wait --for=condition=ready pod -l app=devnov-frontend --timeout=120s
                '''
            }
        }

        stage('Deploy Monitoring Exporter') {
            steps {
                sh '''
                    set -eu
                    export KUBECONFIG=/var/lib/jenkins/.kube/config
                    # Prometheus + Grafana now run on the MASTER in
                    # Docker (see ansible/monitoring-playbook.yml),
                    # and they scrape kube-state-metrics through its
                    # NodePort (:30081) — no port-forward needed.
                    # kube-state-metrics MUST stay in the app cluster:
                    # it reads the Kubernetes API to turn pods into
                    # numbers, and it can only do that from inside.
                    # 00-namespace.yaml goes first on purpose: the old
                    # bug was that `kubectl apply -f kubernetes/monitoring/`
                    # reads files alphabetically and the Namespace lived
                    # in prometheus.yaml, so Grafana/kube-state-metrics
                    # failed with `namespaces "monitoring" not found`
                    # until a second manual apply. That cannot happen
                    # now — the namespace is created first, by Jenkins.
                    kubectl apply -f kubernetes/monitoring/00-namespace.yaml
                    kubectl apply -f kubernetes/kube-state-metrics-nodeport.yaml
                    kubectl -n monitoring rollout status deployment/kube-state-metrics
                    # Print the pods so a failure shows in the Jenkins
                    # log automatically — no manual kubectl check needed.
                    kubectl -n monitoring get pods
                '''
            }
        }

        stage('Run Selenium Tests') {
            steps {
                sh '''
                    set -eu
                    export KUBECONFIG=/var/lib/jenkins/.kube/config
                    # Find the WORKER node's IP. WORKER_IP can also be
                    # set as a Jenkins job parameter / environment
                    # variable — if it is set, it is used as-is.
                    # Otherwise ask the cluster for the first node that
                    # is NOT the control plane, preferring its public
                    # (ExternalIP) address, and falling back to its
                    # private (InternalIP) address if it has no public one.
                    # With kubeadm the NodePort IS published on the
                    # worker node's public IP, so the app is reachable
                    # directly at http://<worker-ip>:30080 — no
                    # port-forward and no minikube ip are needed.
                    WORKER_IP="${WORKER_IP:-$(kubectl get nodes -l '!node-role.kubernetes.io/control-plane' -o jsonpath='{.items[0].status.addresses[?(@.type=="ExternalIP")].address}')}"
                    if [ -z "$WORKER_IP" ]; then
                      WORKER_IP="$(kubectl get nodes -l '!node-role.kubernetes.io/control-plane' -o jsonpath='{.items[0].status.addresses[?(@.type=="InternalIP")].address}')"
                    fi
                    APP_URL="http://$WORKER_IP:30080"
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
