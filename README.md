# template-monorepo-service

## Development

### Install dependencies

```bash
npm i
```

### Add a new dependency

```bash
npm i -w <workspace-name> <package-name>
```

eg:

```bash
npm i -w metric @plerionhq/types-metric
```

### Reflect dependencies changes / Build workspace

To reflect the changes made in monorepo workspace, build the package

```bash
npm run build
```

If you just want to build a specific workspace

```bash
npm run build -w <workspace-name>
```

### Deploy service

```bash
npm run deploy
```

### Publish alpha version of package

```bash
npm run publish-alpha
```

Note: Don't merge the changes made by publish-alpha command to main

### Publish packages(Github Action)

1. Bump version of required packages and commit the changes

```bash
npm run bump-version
```

2. When changes are merged, GH action will auto publish the package
