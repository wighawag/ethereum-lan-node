<script lang="ts">
	import deployments from '../lib/deployments';
</script>

<h1>LAN fixture</h1>
<!-- what the checks look for: the addresses and the chain the page was built with -->
<pre>{JSON.stringify({
		chain: deployments.chain.id,
		genesisHash: deployments.chain.genesisHash,
		Token: deployments.contracts.Token.address,
		Sale: deployments.contracts.Sale.address,
	})}</pre>
