using Azure.Core;
using Azure.Identity;

// Constrain DefaultAzureCredential to the selected operator login, never the Web identity.
if (args.Length != 2 ||
    args[0] is not ("AzureCliCredential" or "AzureDeveloperCliCredential") ||
    args[1] is not ("https://management.azure.com/.default" or "https://cognitiveservices.azure.com/.default"))
{
    Console.Error.WriteLine("Expected an operator credential name and an approved token scope.");
    return 1;
}

Environment.SetEnvironmentVariable("AZURE_TOKEN_CREDENTIALS", args[0]);
try
{
    // Azure.Identity supplies Entra tokens without exposing or storing account keys.
    var credential = new DefaultAzureCredential(new DefaultAzureCredentialOptions
    {
        ExcludeInteractiveBrowserCredential = true
    });
    using var timeout = new CancellationTokenSource(TimeSpan.FromSeconds(60));
    var token = await credential.GetTokenAsync(new TokenRequestContext([args[1]]), timeout.Token);
    Console.Write(token.Token);
    return 0;
}
catch (Exception exception) when (exception is AuthenticationFailedException or CredentialUnavailableException or OperationCanceledException)
{
    Console.Error.WriteLine($"Operator token acquisition failed ({exception.GetType().Name}). Check the selected CLI login.");
    return 1;
}
