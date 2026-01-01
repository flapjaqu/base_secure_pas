# Create build script
cat > build.sh << 'EOL'
#!/bin/bash

# Create bin directory if it doesn't exist
mkdir -p bin

# Build the main executable
fpc -O3 -Sd -Fusrc -FUbin -obin/simonitor src/main.pas

# Set executable permissions
chmod +x bin/simonitor

echo "Build complete. Executable: bin/simonitor"
EOL

# Make build script executable
chmod +x build.sh