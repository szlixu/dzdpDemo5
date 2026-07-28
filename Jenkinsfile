pipeline {
    agent any

    environment {
        BACKEND_DIR    = 'backend'
        FRONTEND_DIR   = 'frontend'
        JAVA_HOME      = tool 'java', type: 'jdk'
        MAVEN_HOME     = tool 'maven', type: 'maven'
        NODE_HOME      = tool 'nodejs', type: 'nodejs'
        DOCKER_REGISTRY = credentials('docker-registry-credentials')
        IMAGE_TAG      = "${BUILD_NUMBER}"
        BACKEND_IMAGE  = "dzdp-backend:${IMAGE_TAG}"
        FRONTEND_IMAGE = "dzdp-frontend:${IMAGE_TAG}"
    }

    stages {

        stage('Checkout') {
            steps {
                checkout scm
            }
        }

        stage('Backend Build & Test') {
            steps {
                dir(BACKEND_DIR) {
                    sh 'mvn clean package -DskipTests=false'
                }
            }
            post {
                always {
                    dir(BACKEND_DIR) {
                        junit testResults: 'target/surefire-reports/**/*.xml'
                    }
                    archiveArtifacts artifacts: 'backend/target/*.jar', fingerprint: true, allowEmptyArchive: true
                }
            }
        }

        stage('Frontend Build') {
            steps {
                dir(FRONTEND_DIR) {
                    sh 'npm ci'
                    sh 'npm run build'
                }
            }
            post {
                always {
                    archiveArtifacts artifacts: 'frontend/dist/**', fingerprint: true, allowEmptyArchive: true
                }
            }
        }

        stage('Backend Docker Build & Push') {
            steps {
                dir(BACKEND_DIR) {
                    sh "docker build -t ${BACKEND_IMAGE} ."
                    sh "docker push ${BACKEND_IMAGE}"
                }
            }
        }

        stage('Frontend Docker Build & Push') {
            steps {
                dir(FRONTEND_DIR) {
                    sh "docker build -t ${FRONTEND_IMAGE} ."
                    sh "docker push ${FRONTEND_IMAGE}"
                }
            }
        }

        stage('Deploy') {
            when {
                branch 'main'
            }
            steps {
                sh "docker pull ${BACKEND_IMAGE}"
                sh "docker pull ${FRONTEND_IMAGE}"
                sh '''
                    docker stop dzdp-backend || true
                    docker rm dzdp-backend || true
                    docker run -d --name dzdp-backend \
                        -p 8080:8080 \
                        -e SPRING_DATASOURCE_URL=jdbc:mysql://192.168.0.225:3306/dzdp5 \
                        -e SPRING_DATASOURCE_USERNAME=dbadmin \
                        -e SPRING_DATASOURCE_PASSWORD=dbadmin@2026 \
                        ${BACKEND_IMAGE}
                '''
                sh '''
                    docker stop dzdp-frontend || true
                    docker rm dzdp-frontend || true
                    docker run -d --name dzdp-frontend \
                        -p 80:80 \
                        ${FRONTEND_IMAGE}
                '''
            }
        }
    }

    post {
        always {
            cleanWs()
        }
        success {
            echo 'Build & Deploy SUCCESS'
        }
        failure {
            echo 'Build & Deploy FAILED'
            mail to: 'dev-team@example.com',
                subject: "Jenkins Build Failed: ${env.JOB_NAME} #${env.BUILD_NUMBER}",
                body: "Please check console output at ${env.BUILD_URL}"
        }
    }
}
