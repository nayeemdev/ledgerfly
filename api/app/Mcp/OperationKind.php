<?php

namespace App\Mcp;

/** Decides which tool runs an operation, so AI clients can ask for confirmation where it matters. */
enum OperationKind: string
{
    case Read = 'read_data';
    case Save = 'save_data';
    case Delete = 'delete_data';
}
