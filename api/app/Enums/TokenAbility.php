<?php

namespace App\Enums;

enum TokenAbility: string
{
    case Full = '*';
    case QuickEntry = 'quick-entry';
    case Mcp = 'mcp';
    case McpRead = 'mcp-read';
}
