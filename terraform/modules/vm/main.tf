resource "azurerm_public_ip" "main" {
  count               = var.vm_count
  name                = "ip-${var.name_prefix}-${count.index}"
  location            = var.location
  resource_group_name = var.resource_group_name
  allocation_method   = "Static"
  sku                 = "Standard"
  tags                = var.practice_tags
}
resource "azurerm_network_interface" "main" {
  count               = var.vm_count
  name                = "nic-${var.name_prefix}-${count.index}"
  location            = var.location
  resource_group_name = var.resource_group_name
  tags                = var.practice_tags

  ip_configuration {
    name                          = "internal"
    subnet_id                     = var.subnet_id
    private_ip_address_allocation = "Dynamic"
    public_ip_address_id          = azurerm_public_ip.main[count.index].id
  }
}
resource "azurerm_linux_virtual_machine" "main" {
  custom_data           = base64encode(file("cloud-init.yaml"))
  count                 = var.vm_count
  name                  = "vm-${var.name_prefix}-${count.index}"
  location              = var.location
  resource_group_name   = var.resource_group_name
  size                  = var.vm_size
  admin_username        = var.admin_user
  network_interface_ids = [azurerm_network_interface.main[count.index].id]
  tags                  = var.practice_tags

  admin_ssh_key {
    username   = var.admin_user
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
