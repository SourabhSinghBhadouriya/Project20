

data "aws_availability_zones" "available" {}







# Force x86_64 Amazon Linux 2 AMI to match t2.micro



data "aws_ami" "aws_linux2_x86" {



  most_recent = true



  owners      = ["amazon"]







  filter {



    name   = "name"



    values = ["amzn2-ami-hvm-*-x86_64-gp2"]



  }







  filter {



    name   = "root-device-type"



    values = ["ebs"]



  }







  filter {



    name   = "virtualization-type"



    values = ["hvm"]



  }







  filter {



    name   = "architecture"



    values = ["x86_64"]



  }



}







################################### NETWORKING #########################################







resource "aws_vpc" "vpc" {



  cidr_block           = var.network_address_space



  enable_dns_support   = true



  enable_dns_hostnames = true



  tags = {

    Name = "tf-web-vpc"



  }



}







resource "aws_internet_gateway" "igw" {



  vpc_id = aws_vpc.vpc.id







  tags = {



    Name = "tf-web-igw"



  }



}







resource "aws_subnet" "subnet" {



  count                   = var.subnet_count



  vpc_id                  = aws_vpc.vpc.id



  cidr_block              = cidrsubnet(var.network_address_space, 8, count.index)



  map_public_ip_on_launch = true



  availability_zone       = data.aws_availability_zones.available.names[count.index]







  tags = {



    Name = "tf-web-subnet-${count.index}"



  }



}







resource "aws_route_table" "rtb" {



  vpc_id = aws_vpc.vpc.id







  route {



    cidr_block = "0.0.0.0/0"



    gateway_id = aws_internet_gateway.igw.id



  }







  tags = {



    Name = "tf-web-public-rt"



  }



}







resource "aws_route_table_association" "rta-subnet" {



  count          = var.subnet_count



  subnet_id      = aws_subnet.subnet[count.index].id



  route_table_id = aws_route_table.rtb.id



}







################################### SECURITY GROUP #####################################







resource "aws_security_group" "web_sg" {



  name        = "web-sg-project20"



  description = "Allow SSH from your IP and HTTP from internet"



  vpc_id      = aws_vpc.vpc.id







  # SSH - restrict to your IP



  ingress {



    description = "SSH from specific IP"



    from_port   = 22



    to_port     = 22



    protocol    = "tcp"



    cidr_blocks = ["223.186.153.90/32"] # Note: Update this if your IP changes



  }







  # HTTP - open to world (Required for Load Balancer and Health Checks)



  ingress {



    description = "HTTP from anywhere"



    from_port   = 80



    to_port     = 80



    protocol    = "tcp"



    cidr_blocks = ["0.0.0.0/0"]



  }







  # Egress - allow updates/install



  egress {



    description = "Allow all outbound"



    from_port   = 0



    to_port     = 0



    protocol    = "-1"



    cidr_blocks = ["0.0.0.0/0"]



  }







  tags = {



    Name = "web-sg"



  }



}







################################### COMPUTE ############################################







resource "aws_instance" "myinstance" {



  count                  = var.instance_count



  ami                    = data.aws_ami.aws_linux2_x86.id



  instance_type          = "t2.micro"



  subnet_id              = aws_subnet.subnet[count.index % var.subnet_count].id



  vpc_security_group_ids = [aws_security_group.web_sg.id]



  key_name               = var.key_name







  root_block_device {



    encrypted   = true



    volume_size = 8



  }







  # NGINX user_data - Modified to show unique server ID for Load Balancing proof



  user_data = <<-EOF



    #!/bin/bash



    set -eux



    yum update -y



    amazon-linux-extras enable nginx1



    yum install -y nginx



    systemctl enable nginx







    # Create HTML with dynamic hostname so we can see which server replies



    cat >/usr/share/nginx/html/index.html <<EOPAGE



    <!doctype html>



    <html>



      <head>



        <title>Project 20 Load Balancer</title>



        <style>



          body { font-family: Arial, sans-serif; margin: 40px; text-align: center; }



          h1 { color: #007bff; }



          .server-id { background: #e2e8f0; padding: 10px; border-radius: 5px; font-weight: bold; display: inline-block;}



        </style>



      </head>



      <body>



        <h1>Project 20: Load Balanced App Deployment</h1>



        <p>This request was handled by:</p>



        <div class="server-id">Server ID: $(hostname -f)</div>



      </body>



    </html>



    EOPAGE







    systemctl start nginx



  EOF







  tags = {



    Name      = "Project20-Web-${count.index + 1}"



    Role      = "web"



    ManagedBy = "terraform"



  }



}







################################### LOAD BALANCER (PROJECT 20 REQUIREMENTS) #############







# 1. Create the Application Load Balancer



resource "aws_lb" "project_alb" {



  name               = "project20-alb"



  internal           = false



  load_balancer_type = "application"



  security_groups    = [aws_security_group.web_sg.id]



  subnets            = aws_subnet.subnet[*].id # Uses the subnets created above







  tags = {



    Name = "Project20-ALB"



  }



}







# 2. Create the Target Group with Health Checks



resource "aws_lb_target_group" "project_tg" {



  name     = "project20-tg"



  port     = 80



  protocol = "HTTP"



  vpc_id   = aws_vpc.vpc.id







  health_check {



    path                = "/"



    protocol            = "HTTP"



    matcher             = "200"



    interval            = 10



    timeout             = 5



    healthy_threshold   = 2



    unhealthy_threshold = 2



  }



}







# 3. Create the Listener to forward traffic



resource "aws_lb_listener" "front_end" {



  load_balancer_arn = aws_lb.project_alb.arn



  port              = "80"



  protocol          = "HTTP"







  default_action {



    type             = "forward"



    target_group_arn = aws_lb_target_group.project_tg.arn



  }



}







# 4. Attach the EC2 instances to the Target Group



resource "aws_lb_target_group_attachment" "attach_instances" {



  count            = var.instance_count



  target_group_arn = aws_lb_target_group.project_tg.arn



  target_id        = aws_instance.myinstance[count.index].id



  port             = 80



}







################################### OUTPUTS ############################################







output "alb_dns_name" {



  description = "The DNS name of the Load Balancer (Use this for your Project 20 screenshot)"



  value       = "http://${aws_lb.project_alb.dns_name}"



}







output "web_instance_public_ips" {



  description = "Public IPs of web instances (for direct access)"



  value       = aws_instance.myinstance[*].public_ip



}
