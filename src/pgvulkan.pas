{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
unit pgvulkan;

{** A minimal Vulkan 1.0 binding, enough for the draw-list backend and example.

  Free Pascal ships no Vulkan unit, and a game already owns its Vulkan device, so
  this unit links no library at build time: it loads libvulkan at run time through
  the dynlibs unit and resolves every entry point with vkGetInstanceProcAddr. It
  declares only the handful of structs and calls pgbackendvk and the enginevk
  example use, not the whole API.

  Handles are 64-bit here. A dispatchable handle (VkInstance, VkDevice, VkQueue,
  VkCommandBuffer) is a pointer and a non-dispatchable one (VkBuffer, VkImage, and
  the rest) is a 64-bit integer; on a 64-bit target both are eight bytes and pass
  in the same register, so one UInt64 type covers both and keeps the structs
  simple. This unit is therefore 64-bit only, which every Vulkan desktop and
  mobile target is.

  Call PgLoadVulkan once to open the library and bind the loader and the two
  global calls, then PgLoadVulkanProcs(instance) after the instance exists to bind
  the rest. Structs follow the C layout (packrecords c); sType must be set on
  every create-info before use. }

{$mode objfpc}{$H+}
{$packrecords c}

interface

uses
  ctypes, dynlibs;

type
  VkFlags       = cuint32;
  VkBool32      = cuint32;
  VkDeviceSize  = cuint64;
  VkResult      = cint32;
  VkHandle      = cuint64;   { dispatchable and non-dispatchable alike, 64-bit }
  PVkHandle     = ^VkHandle;
  PVkFlags      = ^VkFlags;

  TVkFloatArr4  = array[0..3] of cfloat;

  VkExtent3D = record
    width, height, depth: cuint32;
  end;

  VkExtent2D = record
    width, height: cuint32;
  end;

  VkOffset2D = record
    x, y: cint32;
  end;

  VkOffset3D = record
    x, y, z: cint32;
  end;

  VkRect2D = record
    offset: VkOffset2D;
    extent: VkExtent2D;
  end;

  VkViewport = record
    x, y, width, height, minDepth, maxDepth: cfloat;
  end;

  VkApplicationInfo = record
    sType: cuint32; pNext: Pointer;
    pApplicationName: PAnsiChar; applicationVersion: cuint32;
    pEngineName: PAnsiChar; engineVersion: cuint32;
    apiVersion: cuint32;
  end;

  VkInstanceCreateInfo = record
    sType: cuint32; pNext: Pointer; flags: VkFlags;
    pApplicationInfo: ^VkApplicationInfo;
    enabledLayerCount: cuint32; ppEnabledLayerNames: PPAnsiChar;
    enabledExtensionCount: cuint32; ppEnabledExtensionNames: PPAnsiChar;
  end;

  VkDeviceQueueCreateInfo = record
    sType: cuint32; pNext: Pointer; flags: VkFlags;
    queueFamilyIndex: cuint32; queueCount: cuint32;
    pQueuePriorities: ^cfloat;
  end;

  VkDeviceCreateInfo = record
    sType: cuint32; pNext: Pointer; flags: VkFlags;
    queueCreateInfoCount: cuint32; pQueueCreateInfos: ^VkDeviceQueueCreateInfo;
    enabledLayerCount: cuint32; ppEnabledLayerNames: PPAnsiChar;
    enabledExtensionCount: cuint32; ppEnabledExtensionNames: PPAnsiChar;
    pEnabledFeatures: Pointer;
  end;

  VkQueueFamilyProperties = record
    queueFlags: VkFlags; queueCount: cuint32; timestampValidBits: cuint32;
    minImageTransferGranularity: VkExtent3D;
  end;
  PVkQueueFamilyProperties = ^VkQueueFamilyProperties;

  VkMemoryType = record
    propertyFlags: VkFlags; heapIndex: cuint32;
  end;

  VkMemoryHeap = record
    size: VkDeviceSize; flags: VkFlags;
  end;

  VkPhysicalDeviceMemoryProperties = record
    memoryTypeCount: cuint32;
    memoryTypes: array[0..31] of VkMemoryType;
    memoryHeapCount: cuint32;
    memoryHeaps: array[0..15] of VkMemoryHeap;
  end;

  { deviceName lands at offset 20; the tail (UUID, limits, sparse props) is padded
    out so the struct is at least as large as the real one for the driver to fill. }
  VkPhysicalDeviceProperties = record
    apiVersion, driverVersion, vendorID, deviceID, deviceType: cuint32;
    deviceName: array[0..255] of AnsiChar;
    pad: array[0..2047] of Byte;
  end;

  VkMemoryRequirements = record
    size: VkDeviceSize; alignment: VkDeviceSize; memoryTypeBits: cuint32;
  end;

  VkMemoryAllocateInfo = record
    sType: cuint32; pNext: Pointer;
    allocationSize: VkDeviceSize; memoryTypeIndex: cuint32;
  end;

  VkBufferCreateInfo = record
    sType: cuint32; pNext: Pointer; flags: VkFlags;
    size: VkDeviceSize; usage: VkFlags; sharingMode: cuint32;
    queueFamilyIndexCount: cuint32; pQueueFamilyIndices: ^cuint32;
  end;

  VkImageCreateInfo = record
    sType: cuint32; pNext: Pointer; flags: VkFlags;
    imageType: cuint32; format: cuint32; extent: VkExtent3D;
    mipLevels: cuint32; arrayLayers: cuint32; samples: cuint32;
    tiling: cuint32; usage: VkFlags; sharingMode: cuint32;
    queueFamilyIndexCount: cuint32; pQueueFamilyIndices: ^cuint32;
    initialLayout: cuint32;
  end;

  VkComponentMapping = record
    r, g, b, a: cuint32;
  end;

  VkImageSubresourceRange = record
    aspectMask: VkFlags; baseMipLevel: cuint32; levelCount: cuint32;
    baseArrayLayer: cuint32; layerCount: cuint32;
  end;

  VkImageViewCreateInfo = record
    sType: cuint32; pNext: Pointer; flags: VkFlags;
    image: VkHandle; viewType: cuint32; format: cuint32;
    components: VkComponentMapping; subresourceRange: VkImageSubresourceRange;
  end;

  VkSamplerCreateInfo = record
    sType: cuint32; pNext: Pointer; flags: VkFlags;
    magFilter: cuint32; minFilter: cuint32; mipmapMode: cuint32;
    addressModeU: cuint32; addressModeV: cuint32; addressModeW: cuint32;
    mipLodBias: cfloat; anisotropyEnable: VkBool32; maxAnisotropy: cfloat;
    compareEnable: VkBool32; compareOp: cuint32;
    minLod: cfloat; maxLod: cfloat; borderColor: cuint32;
    unnormalizedCoordinates: VkBool32;
  end;

  VkAttachmentDescription = record
    flags: VkFlags; format: cuint32; samples: cuint32;
    loadOp: cuint32; storeOp: cuint32; stencilLoadOp: cuint32; stencilStoreOp: cuint32;
    initialLayout: cuint32; finalLayout: cuint32;
  end;

  VkAttachmentReference = record
    attachment: cuint32; layout: cuint32;
  end;

  VkSubpassDescription = record
    flags: VkFlags; pipelineBindPoint: cuint32;
    inputAttachmentCount: cuint32; pInputAttachments: Pointer;
    colorAttachmentCount: cuint32; pColorAttachments: ^VkAttachmentReference;
    pResolveAttachments: Pointer; pDepthStencilAttachment: Pointer;
    preserveAttachmentCount: cuint32; pPreserveAttachments: ^cuint32;
  end;

  VkRenderPassCreateInfo = record
    sType: cuint32; pNext: Pointer; flags: VkFlags;
    attachmentCount: cuint32; pAttachments: ^VkAttachmentDescription;
    subpassCount: cuint32; pSubpasses: ^VkSubpassDescription;
    dependencyCount: cuint32; pDependencies: Pointer;
  end;

  VkFramebufferCreateInfo = record
    sType: cuint32; pNext: Pointer; flags: VkFlags;
    renderPass: VkHandle; attachmentCount: cuint32; pAttachments: PVkHandle;
    width: cuint32; height: cuint32; layers: cuint32;
  end;

  VkShaderModuleCreateInfo = record
    sType: cuint32; pNext: Pointer; flags: VkFlags;
    codeSize: PtrUInt; pCode: Pointer;
  end;

  VkDescriptorSetLayoutBinding = record
    binding: cuint32; descriptorType: cuint32; descriptorCount: cuint32;
    stageFlags: VkFlags; pImmutableSamplers: Pointer;
  end;

  VkDescriptorSetLayoutCreateInfo = record
    sType: cuint32; pNext: Pointer; flags: VkFlags;
    bindingCount: cuint32; pBindings: ^VkDescriptorSetLayoutBinding;
  end;

  VkPushConstantRange = record
    stageFlags: VkFlags; offset: cuint32; size: cuint32;
  end;

  VkPipelineLayoutCreateInfo = record
    sType: cuint32; pNext: Pointer; flags: VkFlags;
    setLayoutCount: cuint32; pSetLayouts: PVkHandle;
    pushConstantRangeCount: cuint32; pPushConstantRanges: ^VkPushConstantRange;
  end;

  VkPipelineShaderStageCreateInfo = record
    sType: cuint32; pNext: Pointer; flags: VkFlags;
    stage: cuint32; module: VkHandle; pName: PAnsiChar;
    pSpecializationInfo: Pointer;
  end;

  VkVertexInputBindingDescription = record
    binding: cuint32; stride: cuint32; inputRate: cuint32;
  end;

  VkVertexInputAttributeDescription = record
    location: cuint32; binding: cuint32; format: cuint32; offset: cuint32;
  end;

  VkPipelineVertexInputStateCreateInfo = record
    sType: cuint32; pNext: Pointer; flags: VkFlags;
    vertexBindingDescriptionCount: cuint32;
    pVertexBindingDescriptions: ^VkVertexInputBindingDescription;
    vertexAttributeDescriptionCount: cuint32;
    pVertexAttributeDescriptions: ^VkVertexInputAttributeDescription;
  end;

  VkPipelineInputAssemblyStateCreateInfo = record
    sType: cuint32; pNext: Pointer; flags: VkFlags;
    topology: cuint32; primitiveRestartEnable: VkBool32;
  end;

  VkPipelineViewportStateCreateInfo = record
    sType: cuint32; pNext: Pointer; flags: VkFlags;
    viewportCount: cuint32; pViewports: ^VkViewport;
    scissorCount: cuint32; pScissors: ^VkRect2D;
  end;

  VkPipelineRasterizationStateCreateInfo = record
    sType: cuint32; pNext: Pointer; flags: VkFlags;
    depthClampEnable: VkBool32; rasterizerDiscardEnable: VkBool32;
    polygonMode: cuint32; cullMode: VkFlags; frontFace: cuint32;
    depthBiasEnable: VkBool32; depthBiasConstantFactor: cfloat;
    depthBiasClamp: cfloat; depthBiasSlopeFactor: cfloat; lineWidth: cfloat;
  end;

  VkPipelineMultisampleStateCreateInfo = record
    sType: cuint32; pNext: Pointer; flags: VkFlags;
    rasterizationSamples: cuint32; sampleShadingEnable: VkBool32;
    minSampleShading: cfloat; pSampleMask: Pointer;
    alphaToCoverageEnable: VkBool32; alphaToOneEnable: VkBool32;
  end;

  VkPipelineColorBlendAttachmentState = record
    blendEnable: VkBool32;
    srcColorBlendFactor: cuint32; dstColorBlendFactor: cuint32; colorBlendOp: cuint32;
    srcAlphaBlendFactor: cuint32; dstAlphaBlendFactor: cuint32; alphaBlendOp: cuint32;
    colorWriteMask: VkFlags;
  end;

  VkPipelineColorBlendStateCreateInfo = record
    sType: cuint32; pNext: Pointer; flags: VkFlags;
    logicOpEnable: VkBool32; logicOp: cuint32;
    attachmentCount: cuint32; pAttachments: ^VkPipelineColorBlendAttachmentState;
    blendConstants: TVkFloatArr4;
  end;

  VkPipelineDynamicStateCreateInfo = record
    sType: cuint32; pNext: Pointer; flags: VkFlags;
    dynamicStateCount: cuint32; pDynamicStates: ^cuint32;
  end;

  VkGraphicsPipelineCreateInfo = record
    sType: cuint32; pNext: Pointer; flags: VkFlags;
    stageCount: cuint32; pStages: ^VkPipelineShaderStageCreateInfo;
    pVertexInputState: ^VkPipelineVertexInputStateCreateInfo;
    pInputAssemblyState: ^VkPipelineInputAssemblyStateCreateInfo;
    pTessellationState: Pointer;
    pViewportState: ^VkPipelineViewportStateCreateInfo;
    pRasterizationState: ^VkPipelineRasterizationStateCreateInfo;
    pMultisampleState: ^VkPipelineMultisampleStateCreateInfo;
    pDepthStencilState: Pointer;
    pColorBlendState: ^VkPipelineColorBlendStateCreateInfo;
    pDynamicState: ^VkPipelineDynamicStateCreateInfo;
    layout: VkHandle; renderPass: VkHandle; subpass: cuint32;
    basePipelineHandle: VkHandle; basePipelineIndex: cint32;
  end;

  VkDescriptorPoolSize = record
    descriptorType: cuint32; descriptorCount: cuint32;
  end;

  VkDescriptorPoolCreateInfo = record
    sType: cuint32; pNext: Pointer; flags: VkFlags;
    maxSets: cuint32; poolSizeCount: cuint32; pPoolSizes: ^VkDescriptorPoolSize;
  end;

  VkDescriptorSetAllocateInfo = record
    sType: cuint32; pNext: Pointer;
    descriptorPool: VkHandle; descriptorSetCount: cuint32; pSetLayouts: PVkHandle;
  end;

  VkDescriptorImageInfo = record
    sampler: VkHandle; imageView: VkHandle; imageLayout: cuint32;
  end;

  VkWriteDescriptorSet = record
    sType: cuint32; pNext: Pointer;
    dstSet: VkHandle; dstBinding: cuint32; dstArrayElement: cuint32;
    descriptorCount: cuint32; descriptorType: cuint32;
    pImageInfo: ^VkDescriptorImageInfo; pBufferInfo: Pointer; pTexelBufferView: Pointer;
  end;

  VkCommandPoolCreateInfo = record
    sType: cuint32; pNext: Pointer; flags: VkFlags; queueFamilyIndex: cuint32;
  end;

  VkCommandBufferAllocateInfo = record
    sType: cuint32; pNext: Pointer;
    commandPool: VkHandle; level: cuint32; commandBufferCount: cuint32;
  end;

  VkCommandBufferBeginInfo = record
    sType: cuint32; pNext: Pointer; flags: VkFlags; pInheritanceInfo: Pointer;
  end;

  VkClearColorValue = record
    float32: TVkFloatArr4;
  end;

  { the clear-value union; the colour member is the largest, so this covers it }
  VkClearValue = record
    color: VkClearColorValue;
  end;
  PVkClearValue = ^VkClearValue;

  VkRenderPassBeginInfo = record
    sType: cuint32; pNext: Pointer;
    renderPass: VkHandle; framebuffer: VkHandle; renderArea: VkRect2D;
    clearValueCount: cuint32; pClearValues: PVkClearValue;
  end;

  VkImageSubresourceLayers = record
    aspectMask: VkFlags; mipLevel: cuint32; baseArrayLayer: cuint32; layerCount: cuint32;
  end;

  VkBufferImageCopy = record
    bufferOffset: VkDeviceSize; bufferRowLength: cuint32; bufferImageHeight: cuint32;
    imageSubresource: VkImageSubresourceLayers;
    imageOffset: VkOffset3D; imageExtent: VkExtent3D;
  end;
  PVkBufferImageCopy = ^VkBufferImageCopy;

  VkImageMemoryBarrier = record
    sType: cuint32; pNext: Pointer;
    srcAccessMask: VkFlags; dstAccessMask: VkFlags;
    oldLayout: cuint32; newLayout: cuint32;
    srcQueueFamilyIndex: cuint32; dstQueueFamilyIndex: cuint32;
    image: VkHandle; subresourceRange: VkImageSubresourceRange;
  end;
  PVkImageMemoryBarrier = ^VkImageMemoryBarrier;

  VkSubmitInfo = record
    sType: cuint32; pNext: Pointer;
    waitSemaphoreCount: cuint32; pWaitSemaphores: PVkHandle; pWaitDstStageMask: PVkFlags;
    commandBufferCount: cuint32; pCommandBuffers: PVkHandle;
    signalSemaphoreCount: cuint32; pSignalSemaphores: PVkHandle;
  end;

const
  VK_SUCCESS = 0;

  { structure types }
  VK_STRUCTURE_TYPE_APPLICATION_INFO = 0;
  VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO = 1;
  VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO = 2;
  VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO = 3;
  VK_STRUCTURE_TYPE_SUBMIT_INFO = 4;
  VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO = 5;
  VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO = 12;
  VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO = 14;
  VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO = 15;
  VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO = 16;
  VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO = 18;
  VK_STRUCTURE_TYPE_PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO = 19;
  VK_STRUCTURE_TYPE_PIPELINE_INPUT_ASSEMBLY_STATE_CREATE_INFO = 20;
  VK_STRUCTURE_TYPE_PIPELINE_VIEWPORT_STATE_CREATE_INFO = 22;
  VK_STRUCTURE_TYPE_PIPELINE_RASTERIZATION_STATE_CREATE_INFO = 23;
  VK_STRUCTURE_TYPE_PIPELINE_MULTISAMPLE_STATE_CREATE_INFO = 24;
  VK_STRUCTURE_TYPE_PIPELINE_COLOR_BLEND_STATE_CREATE_INFO = 26;
  VK_STRUCTURE_TYPE_PIPELINE_DYNAMIC_STATE_CREATE_INFO = 27;
  VK_STRUCTURE_TYPE_GRAPHICS_PIPELINE_CREATE_INFO = 28;
  VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO = 30;
  VK_STRUCTURE_TYPE_SAMPLER_CREATE_INFO = 31;
  VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO = 32;
  VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO = 33;
  VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO = 34;
  VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET = 35;
  VK_STRUCTURE_TYPE_FRAMEBUFFER_CREATE_INFO = 37;
  VK_STRUCTURE_TYPE_RENDER_PASS_CREATE_INFO = 38;
  VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO = 39;
  VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO = 40;
  VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO = 42;
  VK_STRUCTURE_TYPE_RENDER_PASS_BEGIN_INFO = 43;
  VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER = 45;

  { queue flags }
  VK_QUEUE_GRAPHICS_BIT = $00000001;

  { memory property flags }
  VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT  = $00000001;
  VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT  = $00000002;
  VK_MEMORY_PROPERTY_HOST_COHERENT_BIT = $00000004;

  { buffer / image usage }
  VK_BUFFER_USAGE_TRANSFER_SRC_BIT = $00000001;
  VK_BUFFER_USAGE_TRANSFER_DST_BIT = $00000002;
  VK_BUFFER_USAGE_INDEX_BUFFER_BIT = $00000040;
  VK_BUFFER_USAGE_VERTEX_BUFFER_BIT = $00000080;
  VK_IMAGE_USAGE_TRANSFER_SRC_BIT = $00000001;
  VK_IMAGE_USAGE_TRANSFER_DST_BIT = $00000002;
  VK_IMAGE_USAGE_SAMPLED_BIT = $00000004;
  VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT = $00000010;

  { formats }
  VK_FORMAT_R8_UNORM = 9;
  VK_FORMAT_R8G8B8A8_UNORM = 37;
  VK_FORMAT_B8G8R8A8_UNORM = 44;   { matches a TColor 0xAARRGGBB on little-endian }
  VK_FORMAT_R32G32_SFLOAT = 103;
  VK_FORMAT_R32G32B32A32_SFLOAT = 109;

  { enums }
  VK_IMAGE_TYPE_2D = 1;
  VK_IMAGE_VIEW_TYPE_2D = 1;
  VK_IMAGE_TILING_OPTIMAL = 0;
  VK_IMAGE_TILING_LINEAR = 1;
  VK_SAMPLE_COUNT_1_BIT = $00000001;
  VK_SHARING_MODE_EXCLUSIVE = 0;
  VK_IMAGE_ASPECT_COLOR_BIT = $00000001;
  VK_FILTER_NEAREST = 0;
  VK_FILTER_LINEAR = 1;
  VK_SAMPLER_MIPMAP_MODE_NEAREST = 0;
  VK_SAMPLER_MIPMAP_MODE_LINEAR = 1;
  VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE = 2;
  VK_BORDER_COLOR_FLOAT_TRANSPARENT_BLACK = 0;
  VK_COMPONENT_SWIZZLE_IDENTITY = 0;

  VK_IMAGE_LAYOUT_UNDEFINED = 0;
  VK_IMAGE_LAYOUT_GENERAL = 1;
  VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL = 2;
  VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL = 5;
  VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL = 6;
  VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL = 7;

  VK_ATTACHMENT_LOAD_OP_LOAD = 0;
  VK_ATTACHMENT_LOAD_OP_CLEAR = 1;
  VK_ATTACHMENT_LOAD_OP_DONT_CARE = 2;
  VK_ATTACHMENT_STORE_OP_STORE = 0;
  VK_ATTACHMENT_STORE_OP_DONT_CARE = 1;

  VK_PIPELINE_BIND_POINT_GRAPHICS = 0;
  VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST = 3;
  VK_POLYGON_MODE_FILL = 0;
  VK_CULL_MODE_NONE = 0;
  VK_FRONT_FACE_COUNTER_CLOCKWISE = 0;
  VK_VERTEX_INPUT_RATE_VERTEX = 0;

  VK_BLEND_FACTOR_ONE = 1;
  VK_BLEND_FACTOR_SRC_ALPHA = 6;
  VK_BLEND_FACTOR_ONE_MINUS_SRC_ALPHA = 7;
  VK_BLEND_OP_ADD = 0;
  VK_COLOR_COMPONENT_R_BIT = 1;
  VK_COLOR_COMPONENT_G_BIT = 2;
  VK_COLOR_COMPONENT_B_BIT = 4;
  VK_COLOR_COMPONENT_A_BIT = 8;

  VK_DYNAMIC_STATE_VIEWPORT = 0;
  VK_DYNAMIC_STATE_SCISSOR = 1;

  VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER = 1;
  VK_SHADER_STAGE_VERTEX_BIT = $00000001;
  VK_SHADER_STAGE_FRAGMENT_BIT = $00000010;

  VK_COMMAND_POOL_CREATE_RESET_COMMAND_BUFFER_BIT = $00000002;
  VK_COMMAND_BUFFER_LEVEL_PRIMARY = 0;
  VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT = $00000001;
  VK_INDEX_TYPE_UINT16 = 0;
  VK_SUBPASS_CONTENTS_INLINE = 0;

  { access masks and pipeline stages for barriers }
  VK_ACCESS_TRANSFER_READ_BIT = $00000800;
  VK_ACCESS_TRANSFER_WRITE_BIT = $00001000;
  VK_ACCESS_SHADER_READ_BIT = $00000020;
  VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT = $00000100;
  VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT = $00000001;
  VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT = $00000080;
  VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT = $00000400;
  VK_PIPELINE_STAGE_TRANSFER_BIT = $00001000;

  VK_QUEUE_FAMILY_IGNORED = $FFFFFFFF;
  VK_WHOLE_SIZE = $FFFFFFFFFFFFFFFF;
  VK_API_VERSION_1_0 = (1 shl 22);

var
  { loader and globals }
  vkGetInstanceProcAddr: function(instance: VkHandle; const pName: PAnsiChar): Pointer; cdecl;
  vkCreateInstance: function(const pCreateInfo: Pointer; pAllocator: Pointer; pInstance: PVkHandle): VkResult; cdecl;

  { instance }
  vkDestroyInstance: procedure(instance: VkHandle; pAllocator: Pointer); cdecl;
  vkEnumeratePhysicalDevices: function(instance: VkHandle; pCount: pcuint32; pDevices: PVkHandle): VkResult; cdecl;
  vkGetPhysicalDeviceProperties: procedure(pd: VkHandle; pProps: Pointer); cdecl;
  vkGetPhysicalDeviceQueueFamilyProperties: procedure(pd: VkHandle; pCount: pcuint32; pProps: PVkQueueFamilyProperties); cdecl;
  vkGetPhysicalDeviceMemoryProperties: procedure(pd: VkHandle; pProps: Pointer); cdecl;
  vkCreateDevice: function(pd: VkHandle; const pCreateInfo: Pointer; pAllocator: Pointer; pDevice: PVkHandle): VkResult; cdecl;
  vkDestroyDevice: procedure(device: VkHandle; pAllocator: Pointer); cdecl;
  vkGetDeviceQueue: procedure(device: VkHandle; qfi, qi: cuint32; pQueue: PVkHandle); cdecl;
  vkDeviceWaitIdle: function(device: VkHandle): VkResult; cdecl;
  vkQueueWaitIdle: function(queue: VkHandle): VkResult; cdecl;
  vkQueueSubmit: function(queue: VkHandle; count: cuint32; const pSubmits: Pointer; fence: VkHandle): VkResult; cdecl;

  { memory and buffers }
  vkCreateBuffer: function(device: VkHandle; const pInfo: Pointer; pAlloc: Pointer; pBuffer: PVkHandle): VkResult; cdecl;
  vkDestroyBuffer: procedure(device: VkHandle; buffer: VkHandle; pAlloc: Pointer); cdecl;
  vkGetBufferMemoryRequirements: procedure(device: VkHandle; buffer: VkHandle; pReq: Pointer); cdecl;
  vkBindBufferMemory: function(device: VkHandle; buffer: VkHandle; memory: VkHandle; offset: VkDeviceSize): VkResult; cdecl;
  vkAllocateMemory: function(device: VkHandle; const pInfo: Pointer; pAlloc: Pointer; pMem: PVkHandle): VkResult; cdecl;
  vkFreeMemory: procedure(device: VkHandle; memory: VkHandle; pAlloc: Pointer); cdecl;
  vkMapMemory: function(device: VkHandle; memory: VkHandle; offset, size: VkDeviceSize; flags: VkFlags; ppData: PPointer): VkResult; cdecl;
  vkUnmapMemory: procedure(device: VkHandle; memory: VkHandle); cdecl;

  { images }
  vkCreateImage: function(device: VkHandle; const pInfo: Pointer; pAlloc: Pointer; pImage: PVkHandle): VkResult; cdecl;
  vkDestroyImage: procedure(device: VkHandle; image: VkHandle; pAlloc: Pointer); cdecl;
  vkGetImageMemoryRequirements: procedure(device: VkHandle; image: VkHandle; pReq: Pointer); cdecl;
  vkBindImageMemory: function(device: VkHandle; image: VkHandle; memory: VkHandle; offset: VkDeviceSize): VkResult; cdecl;
  vkCreateImageView: function(device: VkHandle; const pInfo: Pointer; pAlloc: Pointer; pView: PVkHandle): VkResult; cdecl;
  vkDestroyImageView: procedure(device: VkHandle; view: VkHandle; pAlloc: Pointer); cdecl;
  vkCreateSampler: function(device: VkHandle; const pInfo: Pointer; pAlloc: Pointer; pSampler: PVkHandle): VkResult; cdecl;
  vkDestroySampler: procedure(device: VkHandle; sampler: VkHandle; pAlloc: Pointer); cdecl;

  { render pass and framebuffer }
  vkCreateRenderPass: function(device: VkHandle; const pInfo: Pointer; pAlloc: Pointer; pRP: PVkHandle): VkResult; cdecl;
  vkDestroyRenderPass: procedure(device: VkHandle; rp: VkHandle; pAlloc: Pointer); cdecl;
  vkCreateFramebuffer: function(device: VkHandle; const pInfo: Pointer; pAlloc: Pointer; pFB: PVkHandle): VkResult; cdecl;
  vkDestroyFramebuffer: procedure(device: VkHandle; fb: VkHandle; pAlloc: Pointer); cdecl;

  { pipeline }
  vkCreateShaderModule: function(device: VkHandle; const pInfo: Pointer; pAlloc: Pointer; pSM: PVkHandle): VkResult; cdecl;
  vkDestroyShaderModule: procedure(device: VkHandle; sm: VkHandle; pAlloc: Pointer); cdecl;
  vkCreateDescriptorSetLayout: function(device: VkHandle; const pInfo: Pointer; pAlloc: Pointer; pDSL: PVkHandle): VkResult; cdecl;
  vkDestroyDescriptorSetLayout: procedure(device: VkHandle; dsl: VkHandle; pAlloc: Pointer); cdecl;
  vkCreatePipelineLayout: function(device: VkHandle; const pInfo: Pointer; pAlloc: Pointer; pPL: PVkHandle): VkResult; cdecl;
  vkDestroyPipelineLayout: procedure(device: VkHandle; pl: VkHandle; pAlloc: Pointer); cdecl;
  vkCreateGraphicsPipelines: function(device: VkHandle; cache: VkHandle; count: cuint32; const pInfos: Pointer; pAlloc: Pointer; pPipelines: PVkHandle): VkResult; cdecl;
  vkDestroyPipeline: procedure(device: VkHandle; pipeline: VkHandle; pAlloc: Pointer); cdecl;

  { descriptors }
  vkCreateDescriptorPool: function(device: VkHandle; const pInfo: Pointer; pAlloc: Pointer; pDP: PVkHandle): VkResult; cdecl;
  vkDestroyDescriptorPool: procedure(device: VkHandle; dp: VkHandle; pAlloc: Pointer); cdecl;
  vkAllocateDescriptorSets: function(device: VkHandle; const pInfo: Pointer; pSets: PVkHandle): VkResult; cdecl;
  vkUpdateDescriptorSets: procedure(device: VkHandle; writeCount: cuint32; const pWrites: Pointer; copyCount: cuint32; const pCopies: Pointer); cdecl;

  { commands }
  vkCreateCommandPool: function(device: VkHandle; const pInfo: Pointer; pAlloc: Pointer; pCP: PVkHandle): VkResult; cdecl;
  vkDestroyCommandPool: procedure(device: VkHandle; cp: VkHandle; pAlloc: Pointer); cdecl;
  vkAllocateCommandBuffers: function(device: VkHandle; const pInfo: Pointer; pCB: PVkHandle): VkResult; cdecl;
  vkBeginCommandBuffer: function(cb: VkHandle; const pInfo: Pointer): VkResult; cdecl;
  vkEndCommandBuffer: function(cb: VkHandle): VkResult; cdecl;
  vkResetCommandBuffer: function(cb: VkHandle; flags: VkFlags): VkResult; cdecl;

  vkCmdBeginRenderPass: procedure(cb: VkHandle; const pInfo: Pointer; contents: cuint32); cdecl;
  vkCmdEndRenderPass: procedure(cb: VkHandle); cdecl;
  vkCmdBindPipeline: procedure(cb: VkHandle; bindPoint: cuint32; pipeline: VkHandle); cdecl;
  vkCmdBindVertexBuffers: procedure(cb: VkHandle; firstBinding, bindingCount: cuint32; const pBuffers: PVkHandle; const pOffsets: Pointer); cdecl;
  vkCmdBindIndexBuffer: procedure(cb: VkHandle; buffer: VkHandle; offset: VkDeviceSize; indexType: cuint32); cdecl;
  vkCmdBindDescriptorSets: procedure(cb: VkHandle; bindPoint: cuint32; layout: VkHandle; firstSet, setCount: cuint32; const pSets: PVkHandle; dynCount: cuint32; const pDyn: Pointer); cdecl;
  vkCmdPushConstants: procedure(cb: VkHandle; layout: VkHandle; stageFlags: VkFlags; offset, size: cuint32; const pValues: Pointer); cdecl;
  vkCmdSetViewport: procedure(cb: VkHandle; first, count: cuint32; const pViewports: Pointer); cdecl;
  vkCmdSetScissor: procedure(cb: VkHandle; first, count: cuint32; const pScissors: Pointer); cdecl;
  vkCmdDrawIndexed: procedure(cb: VkHandle; indexCount, instanceCount, firstIndex: cuint32; vertexOffset: cint32; firstInstance: cuint32); cdecl;
  vkCmdPipelineBarrier: procedure(cb: VkHandle; srcStage, dstStage: VkFlags; depFlags: VkFlags; mbCount: cuint32; const pMB: Pointer; bbCount: cuint32; const pBB: Pointer; ibCount: cuint32; const pIB: Pointer); cdecl;
  vkCmdCopyBufferToImage: procedure(cb: VkHandle; srcBuffer: VkHandle; dstImage: VkHandle; dstLayout: cuint32; count: cuint32; const pRegions: Pointer); cdecl;
  vkCmdCopyImageToBuffer: procedure(cb: VkHandle; srcImage: VkHandle; srcLayout: cuint32; dstBuffer: VkHandle; count: cuint32; const pRegions: Pointer); cdecl;

{** Open libvulkan and bind the loader plus vkCreateInstance. Returns False if the
  library or the loader entry point is missing. }
function PgLoadVulkan: Boolean;
{** Bind every other entry point against instance. Call once the instance exists.
  Returns False if any entry point is missing. }
function PgLoadVulkanProcs(instance: VkHandle): Boolean;

implementation

var
  FLib: TLibHandle = NilHandle;

function PgLoadVulkan: Boolean;
begin
  PgLoadVulkan := False;
  if FLib = NilHandle then FLib := LoadLibrary('libvulkan.so.1');
  if FLib = NilHandle then FLib := LoadLibrary('libvulkan.so');
  if FLib = NilHandle then exit;
  Pointer(vkGetInstanceProcAddr) := GetProcedureAddress(FLib, 'vkGetInstanceProcAddr');
  if not Assigned(vkGetInstanceProcAddr) then exit;
  { vkCreateInstance resolves against a nil instance through the loader }
  Pointer(vkCreateInstance) := vkGetInstanceProcAddr(0, 'vkCreateInstance');
  PgLoadVulkan := Assigned(vkCreateInstance);
end;

function PgLoadVulkanProcs(instance: VkHandle): Boolean;
var
  ok: Boolean;

  function B(const name: PAnsiChar): Pointer;
  begin
    B := vkGetInstanceProcAddr(instance, name);
    if B = nil then begin
      WriteLn(StdErr, 'pgvulkan: missing entry point ', name);
      ok := False;
    end;
  end;

begin
  ok := True;
  Pointer(vkDestroyInstance) := B('vkDestroyInstance');
  Pointer(vkEnumeratePhysicalDevices) := B('vkEnumeratePhysicalDevices');
  Pointer(vkGetPhysicalDeviceProperties) := B('vkGetPhysicalDeviceProperties');
  Pointer(vkGetPhysicalDeviceQueueFamilyProperties) := B('vkGetPhysicalDeviceQueueFamilyProperties');
  Pointer(vkGetPhysicalDeviceMemoryProperties) := B('vkGetPhysicalDeviceMemoryProperties');
  Pointer(vkCreateDevice) := B('vkCreateDevice');
  Pointer(vkDestroyDevice) := B('vkDestroyDevice');
  Pointer(vkGetDeviceQueue) := B('vkGetDeviceQueue');
  Pointer(vkDeviceWaitIdle) := B('vkDeviceWaitIdle');
  Pointer(vkQueueWaitIdle) := B('vkQueueWaitIdle');
  Pointer(vkQueueSubmit) := B('vkQueueSubmit');

  Pointer(vkCreateBuffer) := B('vkCreateBuffer');
  Pointer(vkDestroyBuffer) := B('vkDestroyBuffer');
  Pointer(vkGetBufferMemoryRequirements) := B('vkGetBufferMemoryRequirements');
  Pointer(vkBindBufferMemory) := B('vkBindBufferMemory');
  Pointer(vkAllocateMemory) := B('vkAllocateMemory');
  Pointer(vkFreeMemory) := B('vkFreeMemory');
  Pointer(vkMapMemory) := B('vkMapMemory');
  Pointer(vkUnmapMemory) := B('vkUnmapMemory');

  Pointer(vkCreateImage) := B('vkCreateImage');
  Pointer(vkDestroyImage) := B('vkDestroyImage');
  Pointer(vkGetImageMemoryRequirements) := B('vkGetImageMemoryRequirements');
  Pointer(vkBindImageMemory) := B('vkBindImageMemory');
  Pointer(vkCreateImageView) := B('vkCreateImageView');
  Pointer(vkDestroyImageView) := B('vkDestroyImageView');
  Pointer(vkCreateSampler) := B('vkCreateSampler');
  Pointer(vkDestroySampler) := B('vkDestroySampler');

  Pointer(vkCreateRenderPass) := B('vkCreateRenderPass');
  Pointer(vkDestroyRenderPass) := B('vkDestroyRenderPass');
  Pointer(vkCreateFramebuffer) := B('vkCreateFramebuffer');
  Pointer(vkDestroyFramebuffer) := B('vkDestroyFramebuffer');

  Pointer(vkCreateShaderModule) := B('vkCreateShaderModule');
  Pointer(vkDestroyShaderModule) := B('vkDestroyShaderModule');
  Pointer(vkCreateDescriptorSetLayout) := B('vkCreateDescriptorSetLayout');
  Pointer(vkDestroyDescriptorSetLayout) := B('vkDestroyDescriptorSetLayout');
  Pointer(vkCreatePipelineLayout) := B('vkCreatePipelineLayout');
  Pointer(vkDestroyPipelineLayout) := B('vkDestroyPipelineLayout');
  Pointer(vkCreateGraphicsPipelines) := B('vkCreateGraphicsPipelines');
  Pointer(vkDestroyPipeline) := B('vkDestroyPipeline');

  Pointer(vkCreateDescriptorPool) := B('vkCreateDescriptorPool');
  Pointer(vkDestroyDescriptorPool) := B('vkDestroyDescriptorPool');
  Pointer(vkAllocateDescriptorSets) := B('vkAllocateDescriptorSets');
  Pointer(vkUpdateDescriptorSets) := B('vkUpdateDescriptorSets');

  Pointer(vkCreateCommandPool) := B('vkCreateCommandPool');
  Pointer(vkDestroyCommandPool) := B('vkDestroyCommandPool');
  Pointer(vkAllocateCommandBuffers) := B('vkAllocateCommandBuffers');
  Pointer(vkBeginCommandBuffer) := B('vkBeginCommandBuffer');
  Pointer(vkEndCommandBuffer) := B('vkEndCommandBuffer');
  Pointer(vkResetCommandBuffer) := B('vkResetCommandBuffer');

  Pointer(vkCmdBeginRenderPass) := B('vkCmdBeginRenderPass');
  Pointer(vkCmdEndRenderPass) := B('vkCmdEndRenderPass');
  Pointer(vkCmdBindPipeline) := B('vkCmdBindPipeline');
  Pointer(vkCmdBindVertexBuffers) := B('vkCmdBindVertexBuffers');
  Pointer(vkCmdBindIndexBuffer) := B('vkCmdBindIndexBuffer');
  Pointer(vkCmdBindDescriptorSets) := B('vkCmdBindDescriptorSets');
  Pointer(vkCmdPushConstants) := B('vkCmdPushConstants');
  Pointer(vkCmdSetViewport) := B('vkCmdSetViewport');
  Pointer(vkCmdSetScissor) := B('vkCmdSetScissor');
  Pointer(vkCmdDrawIndexed) := B('vkCmdDrawIndexed');
  Pointer(vkCmdPipelineBarrier) := B('vkCmdPipelineBarrier');
  Pointer(vkCmdCopyBufferToImage) := B('vkCmdCopyBufferToImage');
  Pointer(vkCmdCopyImageToBuffer) := B('vkCmdCopyImageToBuffer');

  PgLoadVulkanProcs := ok;
end;

end.
