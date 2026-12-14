terraform {
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"
    }
  }
}

provider "azurerm" {
  features {}
}

resource "azurerm_resource_group" "practice" {
  name     = "rg-terraform-practice"
  location = "southafricanorth"
}

resource "azurerm_virtual_network" "main" {
  name                = "vnet-terraform-practice"
  location            = azurerm_resource_group.practice.location
  resource_group_name = azurerm_resource_group.practice.name
  address_space       = ["10.0.0.0/16"]
}

resource "azurerm_subnet" "main" {
  name                 = "subnet-terraform-practice"
  resource_group_name  = azurerm_virtual_network.main.resource_group_name
  virtual_network_name = azurerm_virtual_network.main.name
  address_prefixes     = ["10.0.1.0/24"]
}

resource "azurerm_network_security_group" "main" {
  name                = "nsg-terraform-practice"
  location            = azurerm_resource_group.practice.location
  resource_group_name = azurerm_resource_group.practice.name

  security_rule {
    name                       = "ssh-terraform-practice"
    priority                   = 100
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "22"
    source_address_prefix      = "*"
    destination_address_prefix = "*"
  }
}

resource "azurerm_subnet_network_security_group_association" "main" {
  subnet_id                 = azurerm_subnet.main.id
  network_security_group_id = azurerm_network_security_group.main.id
}

resource "azurerm_public_ip" "main" {
  name                = "ip-terraform-practice"
  location            = azurerm_resource_group.practice.location
  resource_group_name = azurerm_resource_group.practice.name
  allocation_method   = "Static"
}

resource "azurerm_network_interface" "main" {
  name                = "nic-terraform-practice"
  location            = azurerm_resource_group.practice.location
  resource_group_name = azurerm_resource_group.practice.name

  ip_configuration {
    name                          = "internal"
    subnet_id                     = azurerm_subnet.main.id
    private_ip_address_allocation = "Dynamic"
    public_ip_address_id          = azurerm_public_ip.main.id
  }
}
resource "azurerm_linux_virtual_machine" "main" {
  name                  = "vm-terraform-practice"
  location              = azurerm_resource_group.practice.location
  resource_group_name   = azurerm_resource_group.practice.name
  size                  = "Standard_B2ls_v2"
  admin_username        = "azureuser"
  network_interface_ids = [azurerm_network_interface.main.id]
  admin_ssh_key {
    username   = "azureuser"
    public_key = file("~/.ssh/id_ed25519.pub")
  }

  os_disk {
    caching              = "ReadWrite"
    storage_account_type = "Standard_LRS"

  }
  source_image_reference {
    publisher = "Canonical"
    offer     = "ubuntu-24_04-lts"
    sku       = "server"
    version   = "latest"
  }
}
