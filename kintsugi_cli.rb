#!/usr/bin/env ruby

require 'kintsugi_sdk'
require 'tty-prompt'
require 'tty-table'
require 'tty-spinner'
require 'json'
require 'colorize'

class KintsugiCLI
  def initialize
    @prompt = TTY::Prompt.new
    @client = nil
    @api_key = nil
    @organization_id = nil
  end

  def run
    display_welcome
    setup_credentials
    main_menu
  end

  private

  def display_welcome
    puts "\n" + "=" * 60
    puts "🚀 Kintsugi Tax Estimation CLI".center(60).colorize(:cyan)
    puts "=" * 60
    puts "Interactive tax estimation using Kintsugi SDK v5.5.9+".center(60).colorize(:yellow)
    puts "Ruby #{RUBY_VERSION} - Kintsugi SDK Ready".center(60).colorize(:green)
    puts "=" * 60 + "\n"
  end

  def setup_credentials
    puts "🔑 Authentication Setup".colorize(:green)
    puts "-" * 30

    @api_key = @prompt.ask("Enter your Kintsugi API Key:") do |q|
      q.required true
    end

    @organization_id = @prompt.ask("Enter your Organization ID:") do |q|
      q.required true
    end

    enable_debug = @prompt.yes?("Enable debug logging?")

    initialize_client(enable_debug)
  end

  def initialize_client(debug_enabled)
    spinner = TTY::Spinner.new("[:spinner] Initializing Kintsugi client...", format: :dots)
    spinner.auto_spin

    begin
      @client = KintsugiSDK::OpenApiSDK.new
      
      # Set the server URL
      sdk_config = @client.instance_variable_get(:@sdk_configuration)
      sdk_config.server_url = "https://api.trykintsugi.com"
      
      # Update the Faraday client's URL prefix
      faraday_client = sdk_config.instance_variable_get(:@client)
      faraday_client.url_prefix = "https://api.trykintsugi.com"
      
      # Set API key and organization headers
      client_headers = faraday_client.headers
      client_headers["x-api-key"] = @api_key
      client_headers["x-organization-id"] = @organization_id
      
      # Enable debug logging if requested
      if debug_enabled
        sdk_config.instance_variable_set(:@debug_logging, true)
      end
      
      spinner.success("✅ Client initialized successfully!")
    rescue => e
      spinner.error("❌ Failed to initialize client: #{e.message}")
      puts "Please check your API key and organization ID.".colorize(:red)
      exit 1
    end
  end

  def main_menu
    loop do
      puts "\n" + "📋 Main Menu".colorize(:green)
      puts "-" * 20
      
      choice = @prompt.select("What would you like to do?") do |menu|
        menu.choice "🏠 Create Tax Estimation", :estimate_tax
        menu.choice "📊 View Sample Request", :view_sample
        menu.choice "⚙️  Settings", :settings
        menu.choice "❌ Exit", :exit
      end

      case choice
      when :estimate_tax
        create_tax_estimation
      when :view_sample
        view_sample_request
      when :settings
        settings_menu
      when :exit
        puts "\n👋 Goodbye!".colorize(:cyan)
        exit 0
      end
    end
  end

  def create_tax_estimation
    puts "\n🏠 Tax Estimation".colorize(:green)
    puts "-" * 25

    # Get basic transaction info
    external_id = @prompt.ask("Transaction External ID:", default: "txn_#{Time.now.to_i}")
    total_amount = @prompt.ask("Total Amount (USD):", default: "200.0") { |q| q.convert(:float) }
    currency = @prompt.select("Currency:", %w[USD EUR GBP CAD], default: "USD")
    
    # Get transaction date
    date = @prompt.ask("Transaction Date (YYYY-MM-DD):", default: Date.today.to_s) do |q|
      q.validate(/\A\d{4}-\d{2}-\d{2}\z/, "Invalid date format. Use YYYY-MM-DD")
    end

    # Get address information
    address = collect_address_info

    # Get transaction items
    items = collect_transaction_items

    # Build the request
    request = {
      addresses: [address],
      currency: currency,
      date: "#{date}T00:00:00.000000000Z",
      external_id: external_id,
      marketplace: false,
      total_amount: total_amount.to_f,
      transaction_items: items
    }

    # Confirm and submit
    puts "\n📋 Request Summary:".colorize(:yellow)
    puts JSON.pretty_generate(request)
    
    if @prompt.yes?("\nSubmit this tax estimation request?")
      submit_tax_estimation(request)
    else
      puts "Request cancelled.".colorize(:yellow)
    end
  end

  def collect_address_info
    puts "\n📍 Address Information".colorize(:blue)
    puts "-" * 25

    {
      street_1: @prompt.ask("Street Address:", default: "8225 Cross Park Dr"),
      city: @prompt.ask("City:", default: "Austin"),
      state: @prompt.ask("State:", default: "TX"),
      postal_code: @prompt.ask("Postal Code:", default: "78710"),
      country: @prompt.select("Country:", %w[US CA GB DE FR], default: "US"),
      type: "SHIP_TO"
    }
  end

  def collect_transaction_items
    items = []
    
    loop do
      puts "\n📦 Transaction Item #{items.length + 1}".colorize(:blue)
      puts "-" * 30

      item = {
        external_id: @prompt.ask("Product External ID:", default: "Product-#{items.length + 1}"),
        amount: @prompt.ask("Item Amount:", default: "100.0") { |q| q.convert(:float) },
        quantity: @prompt.ask("Quantity:", default: "1.0") { |q| q.convert(:float) },
        product_category: @prompt.select("Product Category:", %w[PHYSICAL DIGITAL SERVICE], default: "PHYSICAL"),
        product_subcategory: @prompt.select("Product Subcategory:", %w[PHYSICAL_GENERAL DIGITAL_GENERAL SERVICE_GENERAL], default: "PHYSICAL_GENERAL"),
        date: "#{Date.today}T00:00:00.000000000Z"
      }

      items << item

      break unless @prompt.yes?("Add another item?")
    end

    items
  end

  def submit_tax_estimation(request)
    spinner = TTY::Spinner.new("[:spinner] Submitting tax estimation request...", format: :dots)
    spinner.auto_spin

    begin
      # Convert hash to SDK model objects
      sdk_request = convert_to_sdk_request(request)
      
      # Make the API call using the SDK
      response = @client.tax_estimation.estimate_tax(request: sdk_request)
      
      spinner.success("✅ Tax estimation completed!")
      
      display_tax_estimation_result(response)
    rescue StandardError => e
      spinner.error("❌ Tax estimation failed: #{e.message}")
      puts "Error details: #{e.class}".colorize(:red)
      puts "This may be due to an SDK parsing issue with the response format.".colorize(:yellow)
    end
  end

  def display_tax_estimation_result(response)
    puts "\n📊 Tax Estimation Result".colorize(:green)
    puts "=" * 50

    # Debug: show response type and available methods
    puts "🔍 Response type: #{response.class}".colorize(:yellow)
    
    # Try multiple ways to access response data
    response_data = {}
    
    begin
      # Method 1: Try to_h
      if response.respond_to?(:to_h)
        response_data = response.to_h
        puts "✅ Using to_h method".colorize(:green)
      # Method 2: Try to_hash  
      elsif response.respond_to?(:to_hash)
        response_data = response.to_hash
        puts "✅ Using to_hash method".colorize(:green)
      else
        # Method 3: Access individual fields
        puts "📋 Accessing individual fields...".colorize(:yellow)
        
        # Get available methods that look like data fields
        data_methods = response.methods.grep(/^[a-z]/).reject { |m| 
          m.to_s.match?(/^(class|methods|inspect|to_s|nil\?|respond_to\?|send|public_send|instance_variable)/)
        }
        
        puts "Available data methods: #{data_methods.sort.join(', ')}".colorize(:cyan)
        
        # Try to build response data from available methods
        data_methods.each do |method|
          begin
            value = response.send(method)
            response_data[method.to_s] = value
          rescue => e
            # Skip methods that error out
          end
        end
      end

      # Extract key fields with better error handling
      external_id = extract_field(response, response_data, [:external_id])
      total_amount = extract_field(response, response_data, [:total_amount])
      tax_amount = extract_field(response, response_data, [:total_tax_amount_calculated])
      tax_rate = extract_field(response, response_data, [:tax_rate_calculated])
      currency = extract_field(response, response_data, [:currency])
      
      # Also get additional fields
      taxable_amount = extract_field(response, response_data, [:taxable_amount])
      nexus_met = extract_field(response, response_data, [:nexus_met])
      has_registration = extract_field(response, response_data, [:has_active_registration])
      
      # Clean up currency display
      currency_display = if currency.respond_to?(:to_s) && currency.to_s.include?("CurrencyEnum")
        currency.to_s.split("::").last.gsub(">", "")
      else
        currency
      end
      
      # Convert tax rate to percentage if it's a decimal
      tax_rate_display = if tax_rate && tax_rate != "N/A"
        if tax_rate.to_f <= 1.0
          "#{(tax_rate.to_f * 100).round(4)}%"
        else
          "#{tax_rate}%"
        end
      else
        "N/A"
      end

      # Create table with headers
      table = TTY::Table.new([
        ["Field", "Value"],
        ["External ID", external_id || "N/A"],
        ["Total Amount", "$#{total_amount || "N/A"}"],
        ["Tax Amount", "$#{tax_amount || "N/A"}"],
        ["Taxable Amount", "$#{taxable_amount || "N/A"}"],
        ["Tax Rate", tax_rate_display],
        ["Currency", currency_display || "N/A"],
        ["Nexus Met", nexus_met ? "✅ Yes" : "❌ No"],
        ["Active Registration", has_registration ? "✅ Yes" : "❌ No"]
      ])

      puts table.render(:ascii, padding: [0, 1])

      # Save to file option
      if @prompt.yes?("\nSave result to file?")
        filename = @prompt.ask("Filename:", default: "tax_estimation_#{Time.now.to_i}.json")
        
        # Prepare data for saving - use to_dict method if available
        save_data = if response.respond_to?(:to_dict)
                      response.to_dict
                    elsif response.respond_to?(:to_json)
                      JSON.parse(response.to_json)
                    else
                      # Fallback: convert manually
                      manual_conversion = {}
                      response_data.each do |key, value|
                        manual_conversion[key] = convert_value_for_json(value)
                      end
                      manual_conversion
                    end
        
        File.write(filename, JSON.pretty_generate(save_data))
        puts "✅ Result saved to #{filename}".colorize(:green)
      end
      
    rescue => e
      puts "⚠️  Error processing response: #{e.message}".colorize(:yellow)
      puts "Response class: #{response.class}".colorize(:yellow)
      
      # Save raw response for debugging
      if @prompt.yes?("\nSave raw response for debugging?")
        filename = @prompt.ask("Filename:", default: "debug_response_#{Time.now.to_i}.txt")
        debug_info = {
          class: response.class.to_s,
          methods: response.methods.sort,
          inspect: response.inspect
        }
        File.write(filename, JSON.pretty_generate(debug_info))
        puts "✅ Debug info saved to #{filename}".colorize(:green)
      end
    end
  end

  def extract_field(response, response_data, field_names)
    # Try hash access first
    field_names.each do |field|
      if response_data.key?(field.to_s)
        return response_data[field.to_s]
      elsif response_data.key?(field)
        return response_data[field]
      end
    end
    
    # Try method access
    field_names.each do |field|
      begin
        if response.respond_to?(field)
          return response.send(field)
        end
      rescue => e
        # Continue to next field
      end
    end
    
    "N/A"
  end

  def convert_value_for_json(value)
    case value
    when String, Numeric, TrueClass, FalseClass, NilClass
      value
    when Array
      value.map { |v| convert_value_for_json(v) }
    when Hash
      value.transform_values { |v| convert_value_for_json(v) }
    else
      if value.respond_to?(:to_dict)
        value.to_dict
      elsif value.respond_to?(:to_h)
        value.to_h
      elsif value.respond_to?(:to_s)
        value.to_s
      else
        value.inspect
      end
    end
  end

  def view_sample_request
    sample = {
      "addresses": [
        {
          "city": "Austin",
          "country": "US",
          "postal_code": "78710",
          "state": "TX",
          "street_1": "8225 Cross Park Dr",
          "type": "SHIP_TO"
        }
      ],
      "currency": "USD",
      "date": "2025-08-19T13:01:29.949000000Z",
      "external_id": "txn_12345",
      "marketplace": false,
      "total_amount": 200.0,
      "transaction_items": [
        {
          "external_id": "Product-001",
          "amount": 100.0,
          "date": "2025-08-19T10:00:00.000000000Z",
          "product_category": "PHYSICAL",
          "product_subcategory": "PHYSICAL_GENERAL",
          "quantity": 2.0
        }
      ]
    }

    puts "\n📄 Sample Request".colorize(:green)
    puts "-" * 20
    puts JSON.pretty_generate(sample)
  end

  def settings_menu
    loop do
      puts "\n⚙️  Settings".colorize(:green)
      puts "-" * 15
      
      choice = @prompt.select("Settings:") do |menu|
        menu.choice "🔑 Update Credentials", :update_credentials
        menu.choice "🐛 Toggle Debug Logging", :toggle_debug
        menu.choice "⬅️  Back to Main Menu", :back
      end

      case choice
      when :update_credentials
        setup_credentials
        break
      when :toggle_debug
        toggle_debug_logging
      when :back
        break
      end
    end
  end

  def toggle_debug_logging
    current_debug = @client.instance_variable_get(:@debug) || false
    new_debug = !current_debug
    
    @client = KintsugiSDK::OpenApiSDK.new
    
    # Set the server URL
    sdk_config = @client.instance_variable_get(:@sdk_configuration)
    sdk_config.server_url = "https://api.trykintsugi.com"
    
    # Update the Faraday client's URL prefix
    faraday_client = sdk_config.instance_variable_get(:@client)
    faraday_client.url_prefix = "https://api.trykintsugi.com"
    
    # Set API key and organization headers
    client_headers = faraday_client.headers
    client_headers["x-api-key"] = @api_key
    client_headers["x-organization-id"] = @organization_id
    
    # Enable debug logging if requested
    if new_debug
      sdk_config.instance_variable_set(:@debug_logging, true)
    end
    
    status = new_debug ? "enabled" : "disabled"
    puts "✅ Debug logging #{status}".colorize(:green)
  end



  def convert_to_sdk_request(request_hash)
    # Convert addresses with proper enums
    addresses = request_hash[:addresses].map do |addr|
      KintsugiSDK::Models::Shared::TransactionAddressPublic.new(
        street_1: addr[:street_1],
        city: addr[:city],
        state: addr[:state],
        postal_code: addr[:postal_code],
        country: KintsugiSDK::Models::Shared::CountryCodeEnum.const_get(addr[:country]),
        type: KintsugiSDK::Models::Shared::AddressType.const_get(addr[:type])
      )
    end

    # Convert transaction items with proper enums
    transaction_items = request_hash[:transaction_items].map do |item|
      KintsugiSDK::Models::Shared::TransactionItemEstimateBase.new(
        external_id: item[:external_id],
        amount: item[:amount],
        quantity: item[:quantity],
        product_category: KintsugiSDK::Models::Shared::ProductCategoryEnum.const_get(item[:product_category]),
        product_subcategory: KintsugiSDK::Models::Shared::ProductSubCategoryEnum.const_get(item[:product_subcategory]),
        date: DateTime.parse(item[:date])
      )
    end

    # Create the transaction estimate request
    transaction_request = KintsugiSDK::Models::Shared::TransactionEstimatePublicRequest.new(
      addresses: addresses,
      currency: KintsugiSDK::Models::Shared::CurrencyEnum.const_get(request_hash[:currency]),
      date: DateTime.parse(request_hash[:date]),
      external_id: request_hash[:external_id],
      marketplace: request_hash[:marketplace],
      total_amount: request_hash[:total_amount],
      transaction_items: transaction_items
    )

    # Create the main request object that wraps the transaction request
    KintsugiSDK::Models::Ops::EstimateTaxV1TaxEstimatePostRequest.new(
      transaction_estimate_public_request: transaction_request
    )
  end
end

# Run the CLI
if __FILE__ == $0
  begin
    cli = KintsugiCLI.new
    cli.run
  rescue Interrupt
    puts "\n\n👋 Goodbye!".colorize(:cyan)
    exit 0
  rescue => e
    puts "\n❌ Unexpected error: #{e.message}".colorize(:red)
    puts "Please check your configuration and try again.".colorize(:yellow)
    exit 1
  end
end
