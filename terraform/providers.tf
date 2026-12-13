terraform {
  required_version = ">= 1.3"
  required_providers {
    yandex = {
      source  = "yandex-cloud/yandex"
      version = ">= 0.120"
    }
  }
}

# Авторизация через переменные окружения YC_TOKEN, YC_CLOUD_ID, YC_FOLDER_ID
provider "yandex" {
  zone = var.zone
}
