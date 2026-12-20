
variable "location" {
  default     = "southafricanorth"
  type        = string
  description = "The location where my server is"
}
variable "vm_size" {
  default     = "Standard_B2ls_v2"
  type        = string
  description = "The size of my vm"

}
variable "admin_user" {
  default     = "azureuser"
  type        = string
  description = "The admin username for logging into the vm"
}
variable "vm_count" {
  default     = 2
  type        = number
  description = "The number of vms terraform is building"

}



variable "ssh_public_key" {}
# test paths-ignore
