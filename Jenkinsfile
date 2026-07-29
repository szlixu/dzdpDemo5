pipeline {
    agent any
    options {
        timestamps()                          // 控制台输出带时间戳
        timeout(time: 30, unit: 'MINUTES')    // 30分钟构建超时自动终止
        disableConcurrentBuilds()             // 禁止并发构建，避免镜像覆盖冲突
        buildDiscarder(logRotator(numToKeepStr: '10')) // 只保留10次构建记录
    }
    parameters {
        choice(
            name: "BUILD_ENV",
            choices: ["dev", "test", "prod"],
            description: "构建&部署环境"
        )
        booleanParam(
            name: "SKIP_TEST",
            defaultValue: true,
            description: "是否跳过后端单元测试"
        )
    }
    environment {
        // 前后端目录
        BACKEND_DIR    = 'backend'
        FRONTEND_DIR   = 'frontend'
        
        // 全局工具（和Jenkins全局工具配置名称保持一致：jdk17 / maven3 / nodejs）
        JAVA_HOME      = tool 'jdk17'
        MAVEN_HOME     = tool 'maven3'
        NODE_HOME      = tool 'nodejs'
        
        // Harbor私有仓库配置
        HARBOR_ADDR    = "192.168.0.225"
        HARBOR_PROJECT = "library"
        // 镜像tag：git短commit（推荐，代码可追溯）
        IMAGE_TAG      = sh(script: "git rev-parse --short HEAD", returnStdout: true).trim()
        // 完整镜像名称（带Harbor仓库地址）
        BACKEND_IMAGE  = "${env.HARBOR_ADDR}/${env.HARBOR_PROJECT}/dzdp-backend:${env.IMAGE_TAG}"
        FRONTEND_IMAGE = "${env.HARBOR_ADDR}/${env.HARBOR_PROJECT}/dzdp-frontend:${env.IMAGE_TAG}"
    }

    stages {
        stage('1. 拉取GitHub代码') {
            steps {
                checkout scm
                sh '''
                    echo "===== 环境信息 ====="
                    echo "JDK路径: ${JAVA_HOME}"
                    echo "Maven路径: ${MAVEN_HOME}"
                    echo "Node路径: ${NODE_HOME}"
                    echo "镜像版本TAG: ${IMAGE_TAG}"
                    echo "部署环境: ${params.BUILD_ENV}"
                    java -version
                    mvn -v
                    node -v
                '''
            }
        }

        stage('2. 后端SpringBoot 编译打包+单元测试') {
            steps {
                dir(BACKEND_DIR) {
                    sh """
                        mvn clean package ${params.SKIP_TEST ? '-DskipTests' : ''} -P${params.BUILD_ENV}
                    """
                }
            }
            post {
                always {
                    dir(BACKEND_DIR) {
                        junit testResults: 'target/surefire-reports/**/*.xml', allowEmptyResults: true
                    }
                    archiveArtifacts artifacts: 'backend/target/*.jar', fingerprint: true, allowEmptyArchive: true
                }
            }
        }

        stage('3. 前端Vue/React 打包构建') {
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

        stage('4. 登录Harbor私有镜像仓库') {
            steps {
                withCredentials([usernamePassword(
                    credentialsId: 'docker-registry-credentials',
                    usernameVariable: 'HARBOR_USER',
                    passwordVariable: 'HARBOR_PASS'
                )]) {
                    sh """
                        docker login ${HARBOR_ADDR} -u ${HARBOR_USER} -p ${HARBOR_PASS}
                    """
                }
            }
        }

        stage('5. 后端镜像构建&推送Harbor') {
            steps {
                dir(BACKEND_DIR) {
                    sh "docker build -t ${BACKEND_IMAGE} ."
                    sh "docker push ${BACKEND_IMAGE}"
                }
            }
        }

        stage('6. 前端镜像构建&推送Harbor') {
            steps {
                dir(FRONTEND_DIR) {
                    sh "docker build -t ${FRONTEND_IMAGE} ."
                    sh "docker push ${FRONTEND_IMAGE}"
                }
            }
        }

        stage('7. 生产环境部署（仅main分支执行）') {
            when {
                allOf {
                    branch 'main'
                    expression { params.BUILD_ENV == "prod" }
                }
            }
            steps {
                // 生产人工确认卡点，防止误发布
                input message: "确认部署镜像到生产环境？\n后端镜像:${BACKEND_IMAGE}\n前端镜像:${FRONTEND_IMAGE}", ok: "确认上线"
                sh "docker pull ${BACKEND_IMAGE}"
                sh "docker pull ${FRONTEND_IMAGE}"
                
                // 重启后端服务
                sh '''
                    docker stop dzdp-backend || true
                    docker rm dzdp-backend || true
                    docker run -d --name dzdp-backend \
                        -p 8080:8080 \
                        --restart always \
                        -e SPRING_PROFILES_ACTIVE=${params.BUILD_ENV} \
                        -e SPRING_DATASOURCE_URL=jdbc:mysql://192.168.0.225:3306/dzdp5 \
                        -e SPRING_DATASOURCE_USERNAME=dbadmin \
                        -e SPRING_DATASOURCE_PASSWORD=dbadmin@2026 \
                        ${BACKEND_IMAGE}
                '''
                // 重启前端服务
                sh '''
                    docker stop dzdp-frontend || true
                    docker rm dzdp-frontend || true
                    docker run -d --name dzdp-frontend \
                        -p 80:80 \
                        --restart always \
                        ${FRONTEND_IMAGE}
                '''
            }
        }
    }

    post {
        always {
            // 退出登录Harbor，清理凭证（需node上下文才能执行sh）
            node('') {
                sh "docker logout ${env.HARBOR_ADDR} || true"
                cleanWs() // 清理工作目录释放磁盘
            }
        }
        success {
            echo """
                =============================================
                流水线执行成功！
                后端镜像: ${env.BACKEND_IMAGE}
                前端镜像: ${env.FRONTEND_IMAGE}
                构建地址: ${env.BUILD_URL}
                =============================================
            """
        }
        failure {
            echo "流水线构建失败，请查看控制台日志排查问题"
            // 构建失败邮件通知
            mail to: 'dev-team@example.com',
                subject: "【构建失败】${env.JOB_NAME} #${env.BUILD_NUMBER}",
                body: """
                    项目构建失败！
                    任务名称：${env.JOB_NAME}
                    构建编号：${env.BUILD_NUMBER}
                    构建地址：${env.BUILD_URL}
                    镜像TAG：${env.IMAGE_TAG}
                    部署环境：${params.BUILD_ENV}
                """
        }
    }
}
