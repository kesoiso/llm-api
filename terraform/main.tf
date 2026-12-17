terraform {
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"
    }
  }
  backend "azurerm" {
    resource_group_name  = "rg-terraform-state"
    storage_account_name = "terraformstorage7274"
    container_name       = "tfstate"
    key                  = "terraform.tfstate"
  }
}

provider "azurerm" {
  features {}
}

resource "azurerm_resource_group" "practice" {
  name     = "rg-${local.name_prefix}"
  location = var.location
  tags     = local.common_tags
}



module "vm" {
  source              = "./modules/vm"
  admin_user          = var.admin_user
  vm_size             = var.vm_size
  location            = var.location
  vm_count            = var.vm_count
  resource_group_name = azurerm_resource_group.practice.name
  practice_tags       = local.common_tags
  name_prefix         = local.name_prefix
  subnet_id           = module.network.subnet_id
  ssh_public_key      = var.ssh_public_key
}


module "network" {
  source              = "./modules/network"
  name_prefix         = local.name_prefix
  location            = var.location
  resource_group_name = azurerm_resource_group.practice.name
  practice_tags       = local.common_tags




}
