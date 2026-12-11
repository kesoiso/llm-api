terraform {
 required_providers {
  azurerm = {
  source = "hashicorp/azurerm"
  version = "~>4.0"
}
}

}
provider "azurerm" {
 features {}

}
resource "azurerm_resource_group" "practice" {
 name = "rg-terraform-practice"
 location = "southafricanorth"  

}
