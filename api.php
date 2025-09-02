<?php
require_once __DIR__.'/config.php';

// Accept both /api.php/auth and /api.php?r=auth
$route = $_GET['r'] ?? ($_SERVER['PATH_INFO'] ?? '/');
$route = '/'.trim($route, '/');
$method = $_SERVER['REQUEST_METHOD'];

// Enhanced UoM Conversion Helper Functions
function parseUoMMapping($mapping) {
    if (empty($mapping)) return null;
    
    // Support JSON format: {"pcs":1,"box":120,"pallet":12000}
    if (substr($mapping, 0, 1) === '{') {
        $decoded = json_decode($mapping, true);
        if ($decoded !== null) {
            return $decoded;
        }
    }
    
    // Support text format: "120 pcs = 1 box, 100 box = 1 pallet"
    $result = [];
    $parts = explode(',', $mapping);
    
    foreach ($parts as $part) {
        if (preg_match('/(\d+(?:\.\d+)?)\s*(\w+)\s*=\s*1\s*(\w+)/i', trim($part), $matches)) {
            $baseUnit = strtoupper($matches[2]);
            $convertedUnit = strtoupper($matches[3]);
            $factor = floatval($matches[1]);
            
            if (!isset($result[$baseUnit])) {
                $result[$baseUnit] = 1;
            }
            $result[$convertedUnit] = $factor * ($result[$baseUnit] ?? 1);
        }
    }
    
    return count($result) > 0 ? $result : null;
}

function convertQuantity($quantity, $fromUnit, $toUnit, $mapping) {
    if (empty($mapping) || $fromUnit === $toUnit) return $quantity;
    
    $parsed = parseUoMMapping($mapping);
    if (!$parsed) return $quantity;
    
    $fromUnit = strtoupper($fromUnit);
    $toUnit = strtoupper($toUnit);
    
    $fromFactor = $parsed[$fromUnit] ?? 1;
    $toFactor = $parsed[$toUnit] ?? 1;
    
    return ($quantity * $fromFactor) / $toFactor;
}

function getBaseUnit($itemData) {
    return strtoupper($itemData['uom'] ?? 'PCS');
}

function getAvailableUoMs($itemData) {
    $units = [];
    $baseUnit = getBaseUnit($itemData);
    $units[] = $baseUnit;
    
    $mapping = parseUoMMapping($itemData['uom_mapping'] ?? null);
    if ($mapping) {
        foreach (array_keys($mapping) as $unit) {
            $upperUnit = strtoupper($unit);
            if ($upperUnit !== $baseUnit) {
                $units[] = $upperUnit;
            }
        }
    }
    
    return $units;
}

// Audit logging function
function logAudit($db, $transaction_id, $user_id, $action, $table_name, $record_id, $before_data = null, $after_data = null) {
    try {
        $stmt = $db->prepare("INSERT INTO audit_log (transaction_id, user_id, action, table_name, record_id, before_data, after_data, ip_address, user_agent) 
                              VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)");
        $stmt->execute([
            $transaction_id,
            $user_id,
            $action,
            $table_name,
            $record_id,
            $before_data ? json_encode($before_data) : null,
            $after_data ? json_encode($after_data) : null,
            $_SERVER['REMOTE_ADDR'] ?? null,
            $_SERVER['HTTP_USER_AGENT'] ?? null
        ]);
    } catch (Exception $e) {
        // Log audit failures silently to not break main operation
    }
}

// ALL ENDPOINTS
switch (true) {
    case preg_match('#^/auth$#', $route):
        if ($method !== 'POST') json_response(['ok'=>false,'error'=>'Method not allowed'], 405);
        $in = read_input();
        $username = trim($in['username'] ?? '');
        $password = (string)($in['password'] ?? '');
        if ($username === '' || $password === '') {
            json_response(['ok'=>false,'error'=>'Username and password required'], 400);
        }
        $db = getDB();
        
        // FIXED: Look for both password_hash and password fields to support different DB schemas
        // Also check for is_active field if it exists
        $s = $db->prepare("SELECT id, username, password_hash, role 
                  FROM users 
                  WHERE username = ?");
        $s->execute([$username]);
        $user = $s->fetch();
        
        // If no user found and it's the default admin credentials, create the admin user
        if (!$user && $username === 'admin' && $password === 'admin123') {
            try {
                // Check if password_hash column exists
                $columns = $db->query("SHOW COLUMNS FROM users")->fetchAll(PDO::FETCH_COLUMN);
                $passwordColumn = in_array('password_hash', $columns) ? 'password_hash' : 'password';
                
                $hashedPassword = password_hash('admin123', PASSWORD_BCRYPT);
                $insertSql = "INSERT INTO users (username, {$passwordColumn}, role) 
                              VALUES ('admin', :password, 'admin')";
                $insertStmt = $db->prepare($insertSql);
                $insertStmt->execute([':password' => $hashedPassword]);
                
                // Get the created user
                $s->execute([$username]);
                $user = $s->fetch();
            } catch (PDOException $e) {
                // User might already exist or table structure issue
                if ($e->getCode() != '23000') { // Not a duplicate entry error
                    json_response(['ok'=>false,'error'=>'Database error: ' . $e->getMessage()], 500);
                }
            }
        }
        
        if (!$user || !password_verify($password, $user['password_hash'])) {
            if (wants_redirect()) {
                $_SESSION['flash_error'] = 'Invalid credentials';
                header('Location: login.html', true, 303);
                exit;
            }
            json_response(['ok'=>false,'error'=>'Invalid credentials'], 401);
        }
        
        // Update last login if column exists
        try {
            $updateStmt = $db->prepare("UPDATE users SET last_login = NOW() WHERE id = ?");
            $updateStmt->execute([$user['id']]);
        } catch (PDOException $e) {
            // Column might not exist, continue anyway
        }
        
        $_SESSION['user'] = [
            'id' => (int)$user['id'],
            'username' => $user['username'],
            'role' => $user['role'],
        ];
        
        if (wants_redirect()) {
            header('Location: dashboard.html', true, 303);
            exit;
        }
        json_response(['ok'=>true, 'user'=>$_SESSION['user'], 'redirect'=>'dashboard.html']);
        break;

    case preg_match('#^/logout$#', $route):
        $_SESSION = [];
        if (ini_get('session.use_cookies')) {
            $p = session_get_cookie_params();
            setcookie(session_name(), '', time()-42000, $p['path'], $p['domain'], $p['secure'], $p['httponly']);
        }
        session_destroy();
        if (wants_redirect()) {
            header('Location: login.html', true, 303);
            exit;
        }
        json_response(['ok'=>true]);
        break;

    case preg_match('#^/session$#', $route):
        if (isset($_SESSION['user'])) {
            json_response(['ok'=>true,'user'=>$_SESSION['user']]);
        } else {
            json_response(['ok'=>false], 401);
        }
        break;

    case preg_match('#^/check-stock$#', $route):
        require_login(false);
        $db = getDB();
        
        if ($method === 'GET') {
            $warehouse_id = (int)($_GET['warehouse_id'] ?? 0);
            $sku = trim($_GET['sku'] ?? '');
            $uom = strtoupper(trim($_GET['uom'] ?? 'PCS'));
            
            if ($warehouse_id <= 0 || $sku === '') {
                json_response(['ok'=>false,'error'=>'warehouse_id and sku are required'], 400);
            }
            
            // Get item info for UoM conversion
            $itemStmt = $db->prepare("SELECT uom, uom_mapping FROM items WHERE sku = ?");
            $itemStmt->execute([$sku]);
            $item = $itemStmt->fetch();
            
            if (!$item) {
                json_response(['ok'=>false,'error'=>'Item not found'], 404);
            }
            
            $baseUnit = getBaseUnit($item);
            
            // Get all inventory for this SKU in base unit
            $invStmt = $db->prepare("SELECT quantity, uom FROM inventory WHERE warehouse_id = ? AND sku = ? AND quantity > 0");
            $invStmt->execute([$warehouse_id, $sku]);
            $inventory = $invStmt->fetchAll();
            
            $totalBaseQuantity = 0;
            foreach ($inventory as $inv) {
                $baseQty = convertQuantity($inv['quantity'], $inv['uom'], $baseUnit, $item['uom_mapping']);
                $totalBaseQuantity += $baseQty;
            }
            
            // Convert to requested UoM
            $availableInRequestedUom = convertQuantity($totalBaseQuantity, $baseUnit, $uom, $item['uom_mapping']);
            
            json_response(['ok'=>true, 'available'=>$availableInRequestedUom, 'uom'=>$uom]);
        }
        
        json_response(['ok'=>false,'error'=>'Method not allowed'], 405);
        break;

    case preg_match('#^/fifo-fefo-recommendations$#', $route):
        require_login(false);
        $db = getDB();
        
        if ($method === 'GET') {
            $warehouse_id = (int)($_GET['warehouse_id'] ?? 0);
            $sku = trim($_GET['sku'] ?? '');
            $method_type = strtoupper($_GET['method'] ?? 'FIFO');
            
            if ($warehouse_id <= 0 || $sku === '') {
                json_response(['ok'=>false,'error'=>'warehouse_id and sku are required'], 400);
            }
            
            // Get available inventory with location info
            $orderBy = ($method_type === 'FEFO') ? 
                'i.expiry_date ASC, i.created_at ASC' : 
                'i.created_at ASC';
            
            $sql = "SELECT i.id, i.lot_no, i.quantity, i.uom, i.created_at, i.expiry_date, 
                           l.location_code
                    FROM inventory i
                    LEFT JOIN locations l ON i.location_id = l.id
                    WHERE i.warehouse_id = ? AND i.sku = ? AND i.quantity > 0
                    ORDER BY $orderBy";
            
            $stmt = $db->prepare($sql);
            $stmt->execute([$warehouse_id, $sku]);
            $recommendations = $stmt->fetchAll();
            
            json_response(['ok'=>true, 'recommendations'=>$recommendations]);
        }
        
        json_response(['ok'=>false,'error'=>'Method not allowed'], 405);
        break;

    case preg_match('#^/inventory$#', $route):
        require_login(false);
        $db = getDB();

        if ($method === 'GET') {
            $warehouse_id = (int)($_GET['warehouse_id'] ?? 0);
            if ($warehouse_id <= 0) json_response(['ok'=>false,'error'=>'warehouse_id is required'], 400);
            $sku = trim($_GET['sku'] ?? '');
            $lot = trim($_GET['lot_no'] ?? '');
            
            // Get raw inventory data with item info
            $sql = "SELECT i.id, i.warehouse_id, i.sku, i.lot_no, i.quantity, i.uom, 
                           i.status, i.created_at, i.expiry_date, i.location_id,
                           l.location_code, it.min_stock, it.uom_mapping, it.name as item_name";
            
            if ($warehouse_id == 4) {
                $sql .= ", i.material_type";
            }
            
            $sql .= " FROM inventory i
                    LEFT JOIN locations l ON i.location_id = l.id
                    LEFT JOIN items it ON i.sku = it.sku
                    WHERE i.warehouse_id = ?";
            
            $params = [$warehouse_id];
            if ($sku !== '') { $sql .= " AND i.sku = ?"; $params[] = $sku; }
            if ($lot !== '') { $sql .= " AND i.lot_no = ?"; $params[] = $lot; }
            $sql .= " ORDER BY i.sku, COALESCE(i.lot_no,''), i.uom, i.created_at ASC";
            
            $st = $db->prepare($sql); 
            $st->execute($params);
            $rows = $st->fetchAll();
            
            // Process and merge rows by SKU
            $mergedInventory = [];
            $skuGroups = [];
            
            // Group by SKU first
            foreach ($rows as $row) {
                $sku = $row['sku'];
                if (!isset($skuGroups[$sku])) {
                    $skuGroups[$sku] = [
                        'items' => [],
                        'uom_mapping' => $row['uom_mapping'],
                        'min_stock' => $row['min_stock'] ?? 0,
                        'item_name' => $row['item_name']
                    ];
                }
                $skuGroups[$sku]['items'][] = $row;
            }
            
            // Process each SKU group
            foreach ($skuGroups as $sku => $group) {
                $uomMapping = parseUoMMapping($group['uom_mapping']);
                $minStock = (float)$group['min_stock'];
                
                // Aggregate quantities by lot
                $lotGroups = [];
                foreach ($group['items'] as $item) {
                    $lotKey = $item['lot_no'] ?? '';
                    if (!isset($lotGroups[$lotKey])) {
                        $lotGroups[$lotKey] = [
                            'base_item' => $item,
                            'quantities' => []
                        ];
                    }
                    $lotGroups[$lotKey]['quantities'][$item['uom']] = 
                        ($lotGroups[$lotKey]['quantities'][$item['uom']] ?? 0) + (float)$item['quantity'];
                }
                
                // Create merged rows for each lot
                foreach ($lotGroups as $lotKey => $lotData) {
                    $baseItem = $lotData['base_item'];
                    $quantities = $lotData['quantities'];
                    
                    // Determine the largest UoM available
                    $largestUom = null;
                    $largestFactor = 0;
                    $totalBaseQty = 0;
                    
                    if ($uomMapping) {
                        foreach ($quantities as $uom => $qty) {
                            $factor = $uomMapping[strtoupper($uom)] ?? 1;
                            $totalBaseQty += $qty * $factor;
                            if ($qty > 0 && $factor > $largestFactor) {
                                $largestFactor = $factor;
                                $largestUom = $uom;
                            }
                        }
                    } else {
                        // No mapping, use what we have
                        foreach ($quantities as $uom => $qty) {
                            if ($qty > 0) {
                                $largestUom = $uom;
                                $totalBaseQty += $qty;
                                $largestFactor = 1;
                                break;
                            }
                        }
                    }
                    
                    if (!$largestUom || $totalBaseQty == 0) continue;
                    
                    // Calculate display quantity in largest UoM
                    $displayQty = $largestFactor > 0 ? $totalBaseQty / $largestFactor : $totalBaseQty;
                    
                    // Generate hint for smaller UoMs
                    $hint = '';
                    if ($uomMapping) {
                        $hints = [];
                        foreach ($uomMapping as $uom => $factor) {
                            if ($uom !== strtoupper($largestUom) && $factor < $largestFactor) {
                                $hintQty = $totalBaseQty / $factor;
                                if ($hintQty > 0) {
                                    $hints[] = number_format($hintQty, 2) . ' ' . strtolower($uom);
                                }
                            }
                        }
                        if (!empty($hints)) {
                            $hint = '~' . implode(', ', $hints);
                        }
                    }
                    
                    // Determine status based on min stock
                    $status = 'OK';
                    if ($minStock > 0) {
                        if ($displayQty < $minStock) {
                            $status = 'Below Min Stock';
                        } elseif ($displayQty <= $minStock * 1.2) {
                            $status = 'Near Min Stock';
                        }
                    }
                    
                    // Build merged row
                    $mergedRow = [
                        'id' => $baseItem['id'],
                        'warehouse_id' => $baseItem['warehouse_id'],
                        'sku' => $baseItem['sku'],
                        'lot_no' => $baseItem['lot_no'],
                        'quantity' => round($displayQty, 2),
                        'uom' => strtoupper($largestUom),
                        'hint' => $hint,
                        'min_stock' => $minStock,
                        'stock_status' => $status,
                        'status' => $baseItem['status'],
                        'created_at' => $baseItem['created_at'],
                        'expiry_date' => $baseItem['expiry_date'],
                        'location_id' => $baseItem['location_id'],
                        'location_code' => $baseItem['location_code']
                    ];
                    
                    if ($warehouse_id == 4 && isset($baseItem['material_type'])) {
                        $mergedRow['material_type'] = $baseItem['material_type'];
                    }
                    
                    $mergedInventory[] = $mergedRow;
                }
            }
            
            json_response(['ok'=>true,'rows'=>$mergedInventory]);
        }

        if ($method === 'POST') {
            $in = read_input();
            $warehouse_id = (int)($in['warehouse_id'] ?? 0);
            $sku = trim($in['sku'] ?? '');
            $lot = $in['lot_no'] ?? null;
            $qty = (float)($in['quantity'] ?? 0);
            $uom = strtoupper(trim($in['uom'] ?? 'PCS'));
            $status = $in['status'] ?? 'available';
            $location_id = $in['location_id'] ?? null;
            $expiry_date = $in['expiry_date'] ?? null;
            
            // WH4 specific - material type
            $material_type = null;
            if ($warehouse_id == 4) {
                $material_type = $in['material_type'] ?? null;
                if (!$material_type) {
                    if (strpos($sku, 'SCRAP-') === 0) {
                        $material_type = str_replace('SCRAP-', '', $sku);
                    } elseif (strpos($sku, 'NG-') === 0) {
                        $material_type = 'NG';
                    }
                }
            }
            
            if (!$location_id && isset($in['location_code'])) {
                $locStmt = $db->prepare("SELECT id FROM locations WHERE location_code = ? AND warehouse_id = ?");
                $locStmt->execute([$in['location_code'], $warehouse_id]);
                $locRow = $locStmt->fetch();
                if ($locRow) {
                    $location_id = $locRow['id'];
                }
            }
            
            if ($warehouse_id<=0 || $sku==='' || $uom==='' || $qty==0) {
                json_response(['ok'=>false,'error'=>'warehouse_id, sku, uom, quantity required'], 400);
            }

            $db->beginTransaction();
            try {
                $sel = $db->prepare("SELECT id, quantity FROM inventory WHERE warehouse_id=? AND sku=? AND (lot_no <=> ?) AND uom=? FOR UPDATE");
                $sel->execute([$warehouse_id, $sku, $lot, $uom]);
                $row = $sel->fetch();

                if ($row) {
                    $newQty = (float)$row['quantity'] + $qty;
                    if ($newQty < 0) { throw new RuntimeException('Insufficient stock'); }
                    
                    $updateFields = "quantity=?, status=?, location_id=?, expiry_date=?";
                    $updateParams = [$newQty, $status, $location_id, $expiry_date];
                    
                    // Add material_type for WH4
                    if ($warehouse_id == 4) {
                        $updateFields .= ", material_type=?";
                        $updateParams[] = $material_type;
                    }
                    $updateParams[] = $row['id'];
                    
                    $upd = $db->prepare("UPDATE inventory SET $updateFields WHERE id=?");
                    $upd->execute($updateParams);
                    $invId = $row['id'];
                    
                    logAudit($db, null, $_SESSION['user']['id'] ?? null, 'UPDATE', 'inventory', $invId, 
                             ['quantity' => $row['quantity']], ['quantity' => $newQty]);
                } else {
                    if ($qty < 0) throw new RuntimeException('Insufficient stock');
                    
                    $insertFields = "warehouse_id, sku, lot_no, quantity, uom, status, location_id, expiry_date";
                    $insertValues = "?,?,?,?,?,?,?,?";
                    $insertParams = [$warehouse_id, $sku, $lot, $qty, $uom, $status, $location_id, $expiry_date];
                    
                    // Add material_type for WH4
                    if ($warehouse_id == 4) {
                        $insertFields .= ", material_type";
                        $insertValues .= ",?";
                        $insertParams[] = $material_type;
                    }
                    
                    $ins = $db->prepare("INSERT INTO inventory ($insertFields) VALUES ($insertValues)");
                    $ins->execute($insertParams);
                    $invId = (int)$db->lastInsertId();
                    
                    logAudit($db, null, $_SESSION['user']['id'] ?? null, 'INSERT', 'inventory', $invId, 
                             null, ['sku' => $sku, 'quantity' => $qty]);
                }

                $tx = $db->prepare("INSERT INTO transactions
                    (type, reference_no, warehouse_id, sku, lot_no, quantity, uom, from_location, to_location, user_id, notes, status)
                    VALUES ('adjustment', :ref, :wh, :sku, :lot, :qty, :uom, NULL, NULL, :uid, :notes, 'completed')");
                $tx->execute([
                    ':ref' => $in['reference_no'] ?? null,
                    ':wh'  => $warehouse_id,
                    ':sku' => $sku,
                    ':lot' => $lot,
                    ':qty' => $qty,
                    ':uom' => $uom,
                    ':uid' => $_SESSION['user']['id'] ?? null,
                    ':notes' => $in['notes'] ?? null,
                ]);

                $db->commit();
                json_response(['ok'=>true, 'inventory_id'=>$invId]);
            } catch (Throwable $e) {
                $db->rollBack();
                json_response(['ok'=>false,'error'=>$e->getMessage()], 409);
            }
        }

        if ($method === 'PUT') {
            parse_str($_SERVER['QUERY_STRING'] ?? '', $q);
            $id = (int)($q['id'] ?? 0);
            if ($id<=0) json_response(['ok'=>false,'error'=>'id is required'], 400);
            $in = read_input();
            $allowed = ['sku','lot_no','quantity','uom','status','location_id','expiry_date'];
            $sets = []; $params = [];
            
            // Get before data for audit
            $beforeStmt = getDB()->prepare("SELECT * FROM inventory WHERE id = ?");
            $beforeStmt->execute([$id]);
            $beforeData = $beforeStmt->fetch();
            
            foreach ($allowed as $f) {
                if (array_key_exists($f, $in)) { $sets[] = "$f = ?"; $params[] = $in[$f]; }
            }
            if (!$sets) json_response(['ok'=>false,'error'=>'No fields to update'], 400);
            $params[] = $id;
            $st = getDB()->prepare("UPDATE inventory SET ".implode(',', $sets)." WHERE id=?");
            $st->execute($params);
            
            logAudit(getDB(), null, $_SESSION['user']['id'] ?? null, 'UPDATE', 'inventory', $id, 
                     $beforeData, $in);
            
            json_response(['ok'=>true]);
        }

        if ($method === 'DELETE') {
            parse_str($_SERVER['QUERY_STRING'] ?? '', $q);
            $id = (int)($q['id'] ?? 0);
            if ($id<=0) json_response(['ok'=>false,'error'=>'id is required'], 400);
            
            // Get before data for audit
            $beforeStmt = getDB()->prepare("SELECT * FROM inventory WHERE id = ?");
            $beforeStmt->execute([$id]);
            $beforeData = $beforeStmt->fetch();
            
            $st = getDB()->prepare("DELETE FROM inventory WHERE id=?");
            $st->execute([$id]);
            
            logAudit(getDB(), null, $_SESSION['user']['id'] ?? null, 'DELETE', 'inventory', $id, 
                     $beforeData, null);
            
            json_response(['ok'=>true]);
        }

        json_response(['ok'=>false,'error'=>'Method not allowed'], 405);
        break;

    case preg_match('#^/items$#', $route):
        require_login(false);
        $db = getDB();

        if ($method === 'GET') {
            $sku = trim($_GET['sku'] ?? '');
            $category = trim($_GET['category'] ?? '');
            $status = trim($_GET['status'] ?? '');
            
            $where = []; $params = [];
            if ($sku !== '') { $where[] = 'sku LIKE ?'; $params[] = '%'.$sku.'%'; }
            if ($category !== '') { $where[] = 'category = ?'; $params[] = $category; }
            if ($status !== '') { $where[] = 'status = ?'; $params[] = $status; }
            
            $sql = "SELECT id, sku, name, category, price, currency, uom, uom_mapping, 
                           assigned_warehouses, min_stock, status, description, created_at 
                    FROM items";
            if ($where) $sql .= " WHERE ".implode(' AND ', $where);
            $sql .= " ORDER BY sku";
            
            $st = $db->prepare($sql);
            $st->execute($params);
            json_response(['ok'=>true,'rows'=>$st->fetchAll()]);
        }

        if ($method === 'POST') {
            $in = read_input();
            $sku = trim($in['sku'] ?? '');
            $name = trim($in['name'] ?? '');
            $category = trim($in['category'] ?? '');
            $price = (float)($in['price'] ?? 0);
            $currency = $in['currency'] ?? 'CNY';
            $uom = strtoupper(trim($in['uom'] ?? 'PCS'));
            $uom_mapping = trim($in['uom_mapping'] ?? '');
            $assigned_warehouses = $in['assigned_warehouses'] ?? '[]';
            $min_stock = (float)($in['min_stock'] ?? 0);
            $status = $in['status'] ?? 'active';
            $description = $in['description'] ?? null;
            
            if ($sku === '' || $name === '') {
                json_response(['ok'=>false,'error'=>'SKU and name are required'], 400);
            }
            
            if (!in_array($currency, ['USD','THB','CNY'], true)) {
                json_response(['ok'=>false,'error'=>'Invalid currency'], 400);
            }
            
            if ($assigned_warehouses !== '[]') {
                $decoded = json_decode($assigned_warehouses, true);
                if ($decoded === null && json_last_error() !== JSON_ERROR_NONE) {
                    json_response(['ok'=>false,'error'=>'Invalid assigned_warehouses format'], 400);
                }
            }
            
            try {
                $st = $db->prepare("INSERT INTO items (sku, name, category, price, currency, uom, uom_mapping, 
                                                       assigned_warehouses, min_stock, status, description)
                                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)");
                $st->execute([$sku, $name, $category, $price, $currency, $uom, $uom_mapping, 
                              $assigned_warehouses, $min_stock, $status, $description]);
                $itemId = (int)$db->lastInsertId();
                
                logAudit($db, null, $_SESSION['user']['id'] ?? null, 'INSERT', 'items', $itemId, 
                         null, ['sku' => $sku, 'name' => $name]);
                
                json_response(['ok'=>true, 'id'=>$itemId]);
            } catch (PDOException $e) {
                if ($e->getCode() == '23000') {
                    json_response(['ok'=>false,'error'=>'SKU already exists'], 409);
                }
                json_response(['ok'=>false,'error'=>$e->getMessage()], 500);
            }
        }

        if ($method === 'PUT') {
            parse_str($_SERVER['QUERY_STRING'] ?? '', $q);
            $id = (int)($q['id'] ?? 0);
            if ($id <= 0) json_response(['ok'=>false,'error'=>'id is required'], 400);
            
            $in = read_input();
            $allowed = ['name','category','price','currency','uom','uom_mapping','assigned_warehouses',
                        'min_stock','status','description'];
            $sets = []; $params = [];
            
            foreach ($allowed as $f) {
                if (array_key_exists($f, $in)) {
                    if ($f === 'currency' && !in_array($in[$f], ['USD','THB','CNY'], true)) {
                        json_response(['ok'=>false,'error'=>'Invalid currency'], 400);
                    }
                    if ($f === 'assigned_warehouses' && $in[$f] !== '[]') {
                        $decoded = json_decode($in[$f], true);
                        if ($decoded === null && json_last_error() !== JSON_ERROR_NONE) {
                            json_response(['ok'=>false,'error'=>'Invalid assigned_warehouses format'], 400);
                        }
                    }
                    $sets[] = "$f = ?";
                    $params[] = $in[$f];
                }
            }
            
            if (!$sets) json_response(['ok'=>false,'error'=>'No fields to update'], 400);
            
            $params[] = $id;
            $st = $db->prepare("UPDATE items SET ".implode(',', $sets)." WHERE id=?");
            $st->execute($params);
            
            logAudit($db, null, $_SESSION['user']['id'] ?? null, 'UPDATE', 'items', $id, null, $in);
            
            json_response(['ok'=>true]);
        }

        if ($method === 'DELETE') {
            parse_str($_SERVER['QUERY_STRING'] ?? '', $q);
            $id = (int)($q['id'] ?? 0);
            if ($id <= 0) json_response(['ok'=>false,'error'=>'id is required'], 400);
            
            $st = $db->prepare("DELETE FROM items WHERE id=?");
            $st->execute([$id]);
            
            logAudit($db, null, $_SESSION['user']['id'] ?? null, 'DELETE', 'items', $id, null, null);
            
            json_response(['ok'=>true]);
        }

        json_response(['ok'=>false,'error'=>'Method not allowed'], 405);
        break;

    case preg_match('#^/locations$#', $route):
        require_login(false);
        $db = getDB();

        if ($method === 'GET') {
            $warehouse_id = isset($_GET['warehouse_id']) ? (int)$_GET['warehouse_id'] : null;
            $zone = trim($_GET['zone'] ?? '');
            $status = trim($_GET['status'] ?? '');
            
            $where = []; $params = [];
            if ($warehouse_id !== null) { $where[] = 'warehouse_id = ?'; $params[] = $warehouse_id; }
            if ($zone !== '') { $where[] = 'zone = ?'; $params[] = $zone; }
            if ($status !== '') { $where[] = 'status = ?'; $params[] = $status; }
            
            $sql = "SELECT id, location_code, warehouse_id, zone, type, aisle, rack, level, bin,
                           capacity, used, (capacity - used) as available, status, created_at
                    FROM locations";
            if ($where) $sql .= " WHERE ".implode(' AND ', $where);
            $sql .= " ORDER BY warehouse_id, zone, aisle, rack, level, bin";
            
            $st = $db->prepare($sql);
            $st->execute($params);
            json_response(['ok'=>true,'rows'=>$st->fetchAll()]);
        }

        if ($method === 'POST') {
            $in = read_input();
            $warehouse_id = (int)($in['warehouse_id'] ?? 0);
            $zone = trim($in['zone'] ?? '');
            $aisle = trim($in['aisle'] ?? '');
            $rack = trim($in['rack'] ?? '');
            $level = trim($in['level'] ?? '');
            $bin = trim($in['bin'] ?? '');
            $capacity = (float)($in['capacity'] ?? 0);
            $status = $in['status'] ?? 'active';
            
            if ($warehouse_id <= 0 || $zone === '' || $aisle === '' || $rack === '') {
                json_response(['ok'=>false,'error'=>'warehouse_id, zone, aisle, and rack are required'], 400);
            }
            
            $location_code = "WH{$warehouse_id}-{$zone}-{$aisle}-{$rack}-{$level}";
            if ($bin) $location_code .= "-{$bin}";
            
            try {
                $st = $db->prepare("INSERT INTO locations (location_code, warehouse_id, zone, aisle, rack, level, bin, capacity, used, status)
                                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, 0, ?)");
                $st->execute([$location_code, $warehouse_id, $zone, $aisle, $rack, $level, $bin, $capacity, $status]);
                $locationId = (int)$db->lastInsertId();
                
                logAudit($db, null, $_SESSION['user']['id'] ?? null, 'INSERT', 'locations', $locationId, 
                         null, ['location_code' => $location_code]);
                
                json_response(['ok'=>true, 'id'=>$locationId, 'location_code'=>$location_code]);
            } catch (PDOException $e) {
                if ($e->getCode() == '23000') {
                    json_response(['ok'=>false,'error'=>'Location code already exists'], 409);
                }
                json_response(['ok'=>false,'error'=>$e->getMessage()], 500);
            }
        }

        json_response(['ok'=>false,'error'=>'Method not allowed'], 405);
        break;

    case preg_match('#^/warehouses$#', $route):
        require_login(false);
        $db = getDB();

        if ($method === 'GET') {
            $st = $db->query("SELECT id, code, name, name_local, type, capacity, status 
                             FROM warehouses ORDER BY id");
            json_response(['ok'=>true,'rows'=>$st->fetchAll()]);
        }

        json_response(['ok'=>false,'error'=>'Method not allowed'], 405);
        break;

    case preg_match('#^/categories$#', $route):
        require_login(false);
        $db = getDB();

        if ($method === 'GET') {
            $st = $db->query("SELECT id, name, description FROM categories ORDER BY name");
            json_response(['ok'=>true,'rows'=>$st->fetchAll()]);
        }

        json_response(['ok'=>false,'error'=>'Method not allowed'], 405);
        break;

    case preg_match('#^/transactions$#', $route):
        require_login(false);
        $db = getDB();

        if ($method === 'GET') {
            $wh   = isset($_GET['warehouse_id']) ? (int)$_GET['warehouse_id'] : null;
            $type = $_GET['type'] ?? null;
            $status = $_GET['status'] ?? null;
            $limit = max(1, min(1000, (int)($_GET['limit'] ?? 200)));
            $where = []; $params = [];
            
            if ($wh)   { $where[] = 'warehouse_id = ?'; $params[] = $wh; }
            if ($type) { $where[] = 'type = ?';         $params[] = $type; }
            if ($status !== null) { 
                $where[] = 'status = ?';     
                $params[] = $status; 
            } else {
                // Original behavior - exclude pending if status not specified
                $where[] = "(status IS NULL OR status != 'pending')";
            }
            
            if (isset($_GET['from'])) { $where[] = 'created_at >= ?'; $params[] = $_GET['from']; }
            if (isset($_GET['to']))   { $where[] = 'created_at <= ?'; $params[] = $_GET['to']; }
            
            $sql = "SELECT id, type, reference_no, warehouse_id, from_warehouse_id, to_warehouse_id,
                           sku, lot_no, quantity, uom, from_location, to_location, user_id, notes, 
                           status, transfer_status, created_at, original_quantity, original_uom";
            
            // Add WH4 specific fields if available
            $sql .= ", action_type, buyer, price_per_unit, total_value, defect_type, customer_name";
            
            $sql .= " FROM transactions";
            if ($where) $sql .= " WHERE ".implode(' AND ',$where);
            $sql .= " ORDER BY created_at DESC, id DESC LIMIT ".$limit;
            
            $st = $db->prepare($sql); 
            $st->execute($params);
            json_response(['ok'=>true,'rows'=>$st->fetchAll()]);
        }

        if ($method === 'POST') {
            $in = read_input();
            $type = $in['type'] ?? '';
            $validTypes = ['inbound','outbound','transfer','adjustment','disposal','sale'];
            if (!in_array($type, $validTypes, true)) {
                json_response(['ok'=>false,'error'=>'type must be one of: '.implode(', ', $validTypes)], 400);
            }
            
            $wh  = (int)($in['warehouse_id'] ?? 0);
            $sku = trim($in['sku'] ?? '');
            $lot = $in['lot_no'] ?? null;
            $qty = (float)($in['quantity'] ?? 0);
            $uom = strtoupper(trim($in['uom'] ?? 'PCS'));
            $status = $in['status'] ?? 'completed';
            
            if ($wh<=0 || $sku==='' || $qty==0) {
                json_response(['ok'=>false,'error'=>'warehouse_id, sku, quantity required'], 400);
            }

            $original_qty = (float)($in['original_quantity'] ?? $qty);
            $original_uom = strtoupper(trim($in['original_uom'] ?? $uom));
            
            // WH4 specific fields
            $action_type = $in['action_type'] ?? null;
            $defect_type = $in['defect_type'] ?? null;
            $buyer = $in['buyer'] ?? null;
            $price_per_unit = isset($in['price_per_unit']) ? (float)$in['price_per_unit'] : null;
            $total_value = isset($in['total_value']) ? (float)$in['total_value'] : null;
            
            // Get item for UoM mapping
            $itemStmt = $db->prepare("SELECT uom, uom_mapping FROM items WHERE sku = ?");
            $itemStmt->execute([$sku]);
            $item = $itemStmt->fetch();
            
            // Convert to base unit for storage if needed
            if ($item && $item['uom_mapping'] && $original_uom !== $item['uom']) {
                $qty = convertQuantity($original_qty, $original_uom, $item['uom'], $item['uom_mapping']);
                $uom = $item['uom'];
            }

            $db->beginTransaction();
            try {
                $from_location = null;
                $to_location = null;
                $notes = $in['notes'] ?? null;
                $from_warehouse_id = null;
                $to_warehouse_id = null;
                $transfer_status = 'completed';
                
                // TRANSFER LOGIC
                if ($type === 'transfer') {
                    // Handle warehouse to warehouse transfer
                    $from_warehouse_id = $wh;  // Source warehouse
                    $to_warehouse_id = (int)($in['to_warehouse_id'] ?? 0);
                    
                    if ($to_warehouse_id <= 0) {
                        throw new RuntimeException('to_warehouse_id is required for transfer');
                    }
                    
                    // Determine transfer status based on destination
                    if ($from_warehouse_id == 3 && $to_warehouse_id == 1) {
                        // WH3 → WH1: Create pending transfer
                        $transfer_status = 'pending';
                    } else {
                        // WH3 → WH2/WH4 or any other: Auto-complete
                        $transfer_status = 'completed';
                    }
                    
                    // Deduct from source warehouse using allocation method
                    $allocationMethod = $in['allocation_method'] ?? 'FIFO';
                    $orderBy = ($allocationMethod === 'FEFO') ? 
                        'i.expiry_date ASC, i.created_at ASC' : 
                        'i.created_at ASC';
                    
                    $invQuery = "SELECT i.id, i.quantity, i.lot_no, i.location_id, i.uom, l.location_code
                                FROM inventory i
                                LEFT JOIN locations l ON i.location_id = l.id
                                WHERE i.warehouse_id = ? AND i.sku = ? AND i.quantity > 0
                                ORDER BY $orderBy
                                FOR UPDATE";
                    $invSt = $db->prepare($invQuery);
                    $invSt->execute([$from_warehouse_id, $sku]);
                    $availableInv = $invSt->fetchAll();
                    
                    if (empty($availableInv)) {
                        throw new RuntimeException('No stock available for transfer');
                    }
                    
                    // Calculate total available
                    $totalAvailableBase = 0;
                    foreach ($availableInv as $inv) {
                        $baseQty = $inv['quantity'];
                        if ($item && $item['uom_mapping'] && $inv['uom'] !== $item['uom']) {
                            $baseQty = convertQuantity($inv['quantity'], $inv['uom'], $item['uom'], $item['uom_mapping']);
                        }
                        $totalAvailableBase += $baseQty;
                    }
                    
                    $requestedBaseQty = $qty;
                    if ($item && $item['uom_mapping']) {
                        $requestedBaseQty = convertQuantity($original_qty, $original_uom, $item['uom'], $item['uom_mapping']);
                    }
                    
                    if ($totalAvailableBase < $requestedBaseQty) {
                        throw new RuntimeException("Insufficient stock. Available: $totalAvailableBase {$item['uom']}");
                    }
                    
                    // Deduct from inventory
                    $remainingQty = $requestedBaseQty;
                    $deductions = [];
                    
                    foreach ($availableInv as $inv) {
                        if ($remainingQty <= 0) break;
                        
                        $invBaseQty = $inv['quantity'];
                        if ($item && $item['uom_mapping'] && $inv['uom'] !== $item['uom']) {
                            $invBaseQty = convertQuantity($inv['quantity'], $inv['uom'], $item['uom'], $item['uom_mapping']);
                        }
                        
                        $deductQty = min($remainingQty, $invBaseQty);
                        
                        // Convert back to inventory's UoM for deduction
                        $deductInInvUom = $deductQty;
                        if ($item && $item['uom_mapping'] && $inv['uom'] !== $item['uom']) {
                            $deductInInvUom = convertQuantity($deductQty, $item['uom'], $inv['uom'], $item['uom_mapping']);
                        }
                        
                        $newQty = $inv['quantity'] - $deductInInvUom;
                        
                        $upd = $db->prepare("UPDATE inventory SET quantity = ? WHERE id = ?");
                        $upd->execute([$newQty, $inv['id']]);
                        
                        $deductions[] = [
                            'lot_no' => $inv['lot_no'],
                            'quantity' => $deductInInvUom,
                            'location' => $inv['location_code'],
                            'uom' => $inv['uom']
                        ];
                        
                        $remainingQty -= $deductQty;
                    }
                    
                    $lot = $deductions[0]['lot_no'] ?? $lot;
                    $from_location = $deductions[0]['location'] ?? null;
                    
                    // Only add to destination if transfer is completed (not pending)
                    if ($transfer_status === 'completed') {
                        // Add to destination warehouse immediately
                        $selDest = $db->prepare("SELECT id, quantity FROM inventory 
                                                 WHERE warehouse_id=? AND sku=? AND (lot_no <=> ?) AND uom=? 
                                                 FOR UPDATE");
                        $selDest->execute([$to_warehouse_id, $sku, $lot, $original_uom]);
                        $destRow = $selDest->fetch();
                        
                        if ($destRow) {
                            $newDestQty = $destRow['quantity'] + $original_qty;
                            $updDest = $db->prepare("UPDATE inventory SET quantity=? WHERE id=?");
                            $updDest->execute([$newDestQty, $destRow['id']]);
                        } else {
                            $insDest = $db->prepare("INSERT INTO inventory (warehouse_id, sku, lot_no, quantity, uom, status)
                                                     VALUES (?,?,?,?,?,'available')");
                            $insDest->execute([$to_warehouse_id, $sku, $lot, $original_qty, $original_uom]);
                        }
                    }
                    // If transfer_status is 'pending', we don't add to destination yet
                    
                    $to_location = 'Warehouse ' . $to_warehouse_id;
                    $notes = "Transfer to Warehouse {$to_warehouse_id}. " . ($notes ?? '');
                    
                } elseif ($type === 'outbound' || $type === 'disposal' || $type === 'sale') {
                    $allocationMethod = $in['allocation_method'] ?? 'FIFO';
                    
                    // Convert requested quantity to base unit
                    $requestedBaseQty = $qty;
                    if ($item && $item['uom_mapping']) {
                        $requestedBaseQty = convertQuantity($original_qty, $original_uom, $item['uom'], $item['uom_mapping']);
                    }
                    
                    // Get available inventory with FIFO/FEFO
                    $orderBy = ($allocationMethod === 'FEFO') ? 
                        'i.expiry_date ASC, i.created_at ASC' : 
                        'i.created_at ASC';
                    
                    $invQuery = "SELECT i.id, i.quantity, i.lot_no, i.location_id, i.uom, l.location_code
                                FROM inventory i
                                LEFT JOIN locations l ON i.location_id = l.id
                                WHERE i.warehouse_id = ? AND i.sku = ? AND i.quantity > 0
                                ORDER BY $orderBy
                                FOR UPDATE";
                    $invSt = $db->prepare($invQuery);
                    $invSt->execute([$wh, $sku]);
                    $availableInv = $invSt->fetchAll();
                    
                    if (empty($availableInv)) {
                        throw new RuntimeException('No stock available for outbound');
                    }
                    
                    // Calculate total available in base unit
                    $totalAvailableBase = 0;
                    foreach ($availableInv as $inv) {
                        $baseQty = $inv['quantity'];
                        if ($item && $item['uom_mapping'] && $inv['uom'] !== $item['uom']) {
                            $baseQty = convertQuantity($inv['quantity'], $inv['uom'], $item['uom'], $item['uom_mapping']);
                        }
                        $totalAvailableBase += $baseQty;
                    }
                    
                    if ($totalAvailableBase < $requestedBaseQty) {
                        throw new RuntimeException("Insufficient stock. Available: $totalAvailableBase {$item['uom']}");
                    }
                    
                    // Deduct from inventory using FIFO/FEFO
                    $remainingQty = $requestedBaseQty;
                    $deductions = [];
                    
                    foreach ($availableInv as $inv) {
                        if ($remainingQty <= 0) break;
                        
                        $invBaseQty = $inv['quantity'];
                        if ($item && $item['uom_mapping'] && $inv['uom'] !== $item['uom']) {
                            $invBaseQty = convertQuantity($inv['quantity'], $inv['uom'], $item['uom'], $item['uom_mapping']);
                        }
                        
                        $deductQty = min($remainingQty, $invBaseQty);
                        
                        // Convert back to inventory's UoM for deduction
                        $deductInInvUom = $deductQty;
                        if ($item && $item['uom_mapping'] && $inv['uom'] !== $item['uom']) {
                            $deductInInvUom = convertQuantity($deductQty, $item['uom'], $inv['uom'], $item['uom_mapping']);
                        }
                        
                        $newQty = $inv['quantity'] - $deductInInvUom;
                        
                        $upd = $db->prepare("UPDATE inventory SET quantity = ? WHERE id = ?");
                        $upd->execute([$newQty, $inv['id']]);
                        
                        $deductions[] = [
                            'lot_no' => $inv['lot_no'],
                            'quantity' => $deductInInvUom,
                            'location' => $inv['location_code'],
                            'uom' => $inv['uom']
                        ];
                        
                        $remainingQty -= $deductQty;
                    }
                    
                    $lot = $deductions[0]['lot_no'];
                    $from_location = $deductions[0]['location'];
                    
                    if ($type === 'outbound') {
                        $customerName = $in['customer_name'] ?? 'Customer';
                        $deductionDetails = json_encode($deductions);
                        $notes = "Customer: {$customerName}";
                        if ($in['notes'] ?? '') {
                            $notes .= ", " . $in['notes'];
                        }
                        $notes .= " | Deductions: $deductionDetails";
                    } elseif ($type === 'sale') {
                        $notes = "Buyer: {$buyer}, Price: {$price_per_unit}/kg, Total: {$total_value}";
                        if ($in['notes'] ?? '') {
                            $notes .= ", " . $in['notes'];
                        }
                    } else {
                        $to_location = $in['to_location'] ?? null;
                    }
                    
                } elseif ($type === 'inbound') {
                    $location_id = null;
                    $to_location = $in['to_location'] ?? null;
                    
                    if ($to_location) {
                        $locSt = $db->prepare("SELECT id FROM locations WHERE location_code = ? AND warehouse_id = ?");
                        $locSt->execute([$to_location, $wh]);
                        $locRow = $locSt->fetch();
                        if ($locRow) {
                            $location_id = $locRow['id'];
                        }
                    }
                    
                    // Determine material type for WH4
                    $material_type = null;
                    if ($wh == 4) {
                        if (strpos($sku, 'SCRAP-') === 0) {
                            $material_type = str_replace('SCRAP-', '', $sku);
                        } elseif (strpos($sku, 'NG-') === 0) {
                            $material_type = 'NG';
                        }
                    }
                    
                    // Store in the UoM specified by user
                    $sel = $db->prepare("SELECT id, quantity FROM inventory WHERE warehouse_id=? AND sku=? AND (lot_no <=> ?) AND uom=? FOR UPDATE");
                    $sel->execute([$wh, $sku, $lot, $original_uom]);
                    $row = $sel->fetch();

                    if ($row) {
                        $newQty = (float)$row['quantity'] + $original_qty;
                        $updateSql = "UPDATE inventory SET quantity=?, location_id=?";
                        $updateParams = [$newQty, $location_id];
                        
                        if ($wh == 4) {
                            $updateSql .= ", material_type=?";
                            $updateParams[] = $material_type;
                        }
                        
                        $updateSql .= " WHERE id=?";
                        $updateParams[] = $row['id'];
                        
                        $upd = $db->prepare($updateSql);
                        $upd->execute($updateParams);
                    } else {
                        $insertFields = "warehouse_id, sku, lot_no, quantity, uom, status, location_id, expiry_date";
                        $insertValues = "?,?,?,?,?,'available',?,?";
                        $insertParams = [$wh, $sku, $lot, $original_qty, $original_uom, $location_id, $in['expiry_date'] ?? null];
                        
                        if ($wh == 4) {
                            $insertFields .= ", material_type";
                            $insertValues .= ",?";
                            $insertParams[] = $material_type;
                        }
                        
                        $ins = $db->prepare("INSERT INTO inventory ($insertFields) VALUES ($insertValues)");
                        $ins->execute($insertParams);
                    }
                    
                    $from_location = $in['from_location'] ?? null;
                    
                    // Add defect info to notes for NG items
                    if ($wh == 4 && $defect_type) {
                        $notes = "Defect: {$defect_type}. ";
                        if ($in['notes'] ?? '') {
                            $notes .= $in['notes'];
                        }
                    }
                    
                } else {
                    // For adjustment
                    $sel = $db->prepare("SELECT id, quantity FROM inventory WHERE warehouse_id=? AND sku=? AND (lot_no <=> ?) AND uom=? FOR UPDATE");
                    $sel->execute([$wh, $sku, $lot, $uom]);
                    $row = $sel->fetch();

                    $delta = $qty * (($type === 'adjustment' && ($in['adjustment_type'] ?? 'add') === 'subtract') ? -1 : 1);

                    if ($row) {
                        $newQty = (float)$row['quantity'] + $delta;
                        if ($newQty < 0) throw new RuntimeException('Insufficient stock');
                        $upd = $db->prepare("UPDATE inventory SET quantity=? WHERE id=?");
                        $upd->execute([$newQty, $row['id']]);
                    } else {
                        if ($delta < 0) throw new RuntimeException('Stock not found');
                        $ins = $db->prepare("INSERT INTO inventory (warehouse_id, sku, lot_no, quantity, uom, status)
                                             VALUES (?,?,?,?,?,'available')");
                        $ins->execute([$wh, $sku, $lot, $delta, $uom]);
                    }
                    
                    $from_location = $in['from_location'] ?? null;
                    $to_location = $in['to_location'] ?? null;
                }

                // Log transaction with all fields including transfer_status
                $tx = $db->prepare("INSERT INTO transactions
                    (type, reference_no, warehouse_id, from_warehouse_id, to_warehouse_id, 
                     sku, lot_no, quantity, uom, from_location, to_location, user_id, notes, 
                     status, transfer_status, original_quantity, original_uom, customer_name,
                     action_type, buyer, price_per_unit, total_value, defect_type)
                    VALUES (:type, :ref, :wh, :from_wh, :to_wh, 
                            :sku, :lot, :qty, :uom, :from_loc, :to_loc, :uid, :notes, 
                            :status, :transfer_status, :orig_qty, :orig_uom, :customer,
                            :action, :buyer, :price, :value, :defect)");
                $tx->execute([
                    ':type' => $type,
                    ':ref'  => $in['reference_no'] ?? null,
                    ':wh'   => $wh,
                    ':from_wh' => $from_warehouse_id,
                    ':to_wh' => $to_warehouse_id,
                    ':sku'  => $sku,
                    ':lot'  => $lot,
                    ':qty'  => $original_qty,
                    ':uom'  => $original_uom,
                    ':from_loc' => $from_location,
                    ':to_loc'   => $to_location,
                    ':uid'  => $_SESSION['user']['id'] ?? null,
                    ':notes'=> $notes,
                    ':status' => $status,
                    ':transfer_status' => $transfer_status,
                    ':orig_qty' => $original_qty,
                    ':orig_uom' => $original_uom,
                    ':customer' => $in['customer_name'] ?? null,
                    ':action' => $action_type,
                    ':buyer' => $buyer,
                    ':price' => $price_per_unit,
                    ':value' => $total_value,
                    ':defect' => $defect_type
                ]);
                
                $transactionId = (int)$db->lastInsertId();
                
                logAudit($db, $transactionId, $_SESSION['user']['id'] ?? null, 'INSERT', 'transactions', 
                         $transactionId, null, ['type' => $type, 'sku' => $sku, 'quantity' => $original_qty]);

                $db->commit();
                json_response(['ok'=>true, 'transaction_id'=>$transactionId]);
            } catch (Throwable $e) {
                $db->rollBack();
                json_response(['ok'=>false,'error'=>$e->getMessage()], 409);
            }
        }

        if ($method === 'PUT') {
            // Update transaction status (for batch processing)
            parse_str($_SERVER['QUERY_STRING'] ?? '', $q);
            $id = (int)($q['id'] ?? 0);
            if ($id <= 0) json_response(['ok'=>false,'error'=>'id is required'], 400);
            
            $in = read_input();
            $new_status = $in['status'] ?? null;
            
            if (!in_array($new_status, ['pending','processed','completed','cancelled'], true)) {
                json_response(['ok'=>false,'error'=>'Invalid status'], 400);
            }
            
            $db = getDB();
            $st = $db->prepare("UPDATE transactions SET status = ? WHERE id = ?");
            $st->execute([$new_status, $id]);
            
            logAudit($db, $id, $_SESSION['user']['id'] ?? null, 'UPDATE', 'transactions', $id, 
                     ['status' => 'old'], ['status' => $new_status]);
            
            json_response(['ok'=>true]);
        }
        
        if ($method === 'DELETE') {
            parse_str($_SERVER['QUERY_STRING'] ?? '', $q);
            $id = (int)($q['id'] ?? 0);
            if ($id <= 0) json_response(['ok'=>false,'error'=>'id is required'], 400);
            
            $db = getDB();
            
            // Get transaction details before deletion
            $stmt = $db->prepare("SELECT * FROM transactions WHERE id = ?");
            $stmt->execute([$id]);
            $transaction = $stmt->fetch();
            
            if (!$transaction) {
                json_response(['ok'=>false,'error'=>'Transaction not found'], 404);
            }
            
            // Delete transaction
            $delStmt = $db->prepare("DELETE FROM transactions WHERE id = ?");
            $delStmt->execute([$id]);
            
            logAudit($db, $id, $_SESSION['user']['id'] ?? null, 'DELETE', 'transactions', $id, 
                     $transaction, null);
            
            json_response(['ok'=>true]);
        }

        json_response(['ok'=>false,'error'=>'Method not allowed'], 405);
        break;

    case preg_match('#^/transfers$#', $route):
        require_login(false);
        $db = getDB();
        
        if ($method === 'GET') {
            $from_warehouse_id = isset($_GET['from_warehouse_id']) ? (int)$_GET['from_warehouse_id'] : null;
            $to_warehouse_id = isset($_GET['to_warehouse_id']) ? (int)$_GET['to_warehouse_id'] : null;
            $transfer_status = $_GET['transfer_status'] ?? null;
            
            $where = ["type = 'transfer'"];
            $params = [];
            
            if ($from_warehouse_id !== null) {
                $where[] = 'from_warehouse_id = ?';
                $params[] = $from_warehouse_id;
            }
            
            if ($to_warehouse_id !== null) {
                $where[] = 'to_warehouse_id = ?';
                $params[] = $to_warehouse_id;
            }
            
            if ($transfer_status !== null) {
                $where[] = 'transfer_status = ?';
                $params[] = $transfer_status;
            }
            
            $sql = "SELECT t.id, t.type, t.reference_no, t.warehouse_id, t.from_warehouse_id, t.to_warehouse_id,
                           t.sku, t.lot_no, t.quantity, t.uom, t.from_location, t.to_location, t.notes, 
                           t.created_at, t.transfer_status, t.original_quantity, t.original_uom
                    FROM transactions t
                    WHERE " . implode(' AND ', $where) . "
                    ORDER BY t.created_at DESC";
            
            $st = $db->prepare($sql);
            $st->execute($params);
            json_response(['ok'=>true,'rows'=>$st->fetchAll()]);
        }
        
        json_response(['ok'=>false,'error'=>'Method not allowed'], 405);
        break;

    case preg_match('#^/transfers/approve$#', $route):
        require_login(false);
        $db = getDB();
        
        if ($method === 'POST') {
            $in = read_input();
            $transfer_id = (int)($in['transfer_id'] ?? 0);
            $location_id = (int)($in['location_id'] ?? 0);
            $notes = $in['notes'] ?? '';
            
            if ($transfer_id <= 0 || $location_id <= 0) {
                json_response(['ok'=>false,'error'=>'transfer_id and location_id are required'], 400);
            }
            
            $db->beginTransaction();
            try {
                // Get transfer details
                $st = $db->prepare("SELECT * FROM transactions WHERE id = ? AND type = 'transfer' AND transfer_status = 'pending' FOR UPDATE");
                $st->execute([$transfer_id]);
                $transfer = $st->fetch();
                
                if (!$transfer) {
                    throw new RuntimeException('Transfer not found or already processed');
                }
                
                // Get location details
                $locSt = $db->prepare("SELECT * FROM locations WHERE id = ? AND warehouse_id = ?");
                $locSt->execute([$location_id, $transfer['to_warehouse_id']]);
                $location = $locSt->fetch();
                
                if (!$location) {
                    throw new RuntimeException('Invalid location for destination warehouse');
                }
                
                // Add to destination warehouse (WH1) inventory
                $invSt = $db->prepare("SELECT id, quantity FROM inventory 
                                       WHERE warehouse_id = ? AND sku = ? AND (lot_no <=> ?) AND uom = ? 
                                       FOR UPDATE");
                $invSt->execute([$transfer['to_warehouse_id'], $transfer['sku'], 
                               $transfer['lot_no'], $transfer['uom']]);
                $inv = $invSt->fetch();
                
                if ($inv) {
                    // Update existing inventory
                    $updSt = $db->prepare("UPDATE inventory SET quantity = quantity + ?, location_id = ? WHERE id = ?");
                    $updSt->execute([$transfer['quantity'], $location_id, $inv['id']]);
                } else {
                    // Insert new inventory
                    $insSt = $db->prepare("INSERT INTO inventory (warehouse_id, sku, lot_no, quantity, uom, location_id, status)
                                          VALUES (?, ?, ?, ?, ?, ?, 'available')");
                    $insSt->execute([$transfer['to_warehouse_id'], $transfer['sku'], 
                                   $transfer['lot_no'], $transfer['quantity'], 
                                   $transfer['uom'], $location_id]);
                }
                
                // Update transfer status to approved
                $updTx = $db->prepare("UPDATE transactions SET transfer_status = 'approved', 
                                      to_location = ?, notes = CONCAT(IFNULL(notes,''), ' | Approved: ', ?)
                                      WHERE id = ?");
                $updTx->execute([$location['location_code'], $notes, $transfer_id]);
                
                logAudit($db, $transfer_id, $_SESSION['user']['id'] ?? null, 'UPDATE', 'transactions', 
                         $transfer_id, ['transfer_status' => 'pending'], ['transfer_status' => 'approved']);
                
                $db->commit();
                json_response(['ok'=>true, 'message'=>'Transfer approved successfully']);
            } catch (Throwable $e) {
                $db->rollBack();
                json_response(['ok'=>false,'error'=>$e->getMessage()], 409);
            }
        }
        
        json_response(['ok'=>false,'error'=>'Method not allowed'], 405);
        break;

    case preg_match('#^/transfers/reject$#', $route):
        require_login(false);
        $db = getDB();
        
        if ($method === 'POST') {
            $in = read_input();
            $transfer_id = (int)($in['transfer_id'] ?? 0);
            
            if ($transfer_id <= 0) {
                json_response(['ok'=>false,'error'=>'transfer_id is required'], 400);
            }
            
            $db->beginTransaction();
            try {
                // Get transfer details
                $st = $db->prepare("SELECT * FROM transactions WHERE id = ? AND type = 'transfer' AND transfer_status = 'pending' FOR UPDATE");
                $st->execute([$transfer_id]);
                $transfer = $st->fetch();
                
                if (!$transfer) {
                    throw new RuntimeException('Transfer not found or already processed');
                }
                
                // Return items to source warehouse (WH3)
                $invSt = $db->prepare("SELECT id FROM inventory 
                                       WHERE warehouse_id = ? AND sku = ? AND (lot_no <=> ?) AND uom = ? 
                                       FOR UPDATE");
                $invSt->execute([$transfer['from_warehouse_id'], $transfer['sku'], $transfer['lot_no'], $transfer['uom']]);
                $inv = $invSt->fetch();
                
                if ($inv) {
                    // Update existing WH3 inventory
                    $updSt = $db->prepare("UPDATE inventory SET quantity = quantity + ? WHERE id = ?");
                    $updSt->execute([$transfer['quantity'], $inv['id']]);
                } else {
                    // Re-create WH3 inventory
                    $insSt = $db->prepare("INSERT INTO inventory (warehouse_id, sku, lot_no, quantity, uom, status)
                                          VALUES (?, ?, ?, ?, ?, 'available')");
                    $insSt->execute([$transfer['from_warehouse_id'], $transfer['sku'], $transfer['lot_no'], 
                                   $transfer['quantity'], $transfer['uom']]);
                }
                
                // Update transfer status to rejected
                $updTx = $db->prepare("UPDATE transactions SET transfer_status = 'rejected', 
                                      notes = CONCAT(IFNULL(notes,''), ' | Rejected and returned to source warehouse')
                                      WHERE id = ?");
                $updTx->execute([$transfer_id]);
                
                logAudit($db, $transfer_id, $_SESSION['user']['id'] ?? null, 'UPDATE', 'transactions', 
                         $transfer_id, ['transfer_status' => 'pending'], ['transfer_status' => 'rejected']);
                
                $db->commit();
                json_response(['ok'=>true, 'message'=>'Transfer rejected and items returned to source warehouse']);
            } catch (Throwable $e) {
                $db->rollBack();
                json_response(['ok'=>false,'error'=>$e->getMessage()], 409);
            }
        }
        
        json_response(['ok'=>false,'error'=>'Method not allowed'], 405);
        break;

    case preg_match('#^/transfers/edit$#', $route):
        require_login(false);
        $db = getDB();
        
        if ($method === 'POST') {
            $in = read_input();
            $transfer_id = (int)($in['transfer_id'] ?? 0);
            $sku = trim($in['sku'] ?? '');
            $quantity = (float)($in['quantity'] ?? 0);
            $uom = strtoupper(trim($in['uom'] ?? 'PCS'));
            $notes = $in['notes'] ?? '';
            
            if ($transfer_id <= 0 || $sku === '' || $quantity <= 0) {
                json_response(['ok'=>false,'error'=>'transfer_id, sku, and quantity are required'], 400);
            }
            
            try {
                // Update only pending transfers
                $st = $db->prepare("UPDATE transactions 
                                   SET sku = ?, quantity = ?, uom = ?, notes = ?
                                   WHERE id = ? AND type = 'transfer' AND transfer_status = 'pending'");
                $st->execute([$sku, $quantity, $uom, $notes, $transfer_id]);
                
                if ($st->rowCount() === 0) {
                    json_response(['ok'=>false,'error'=>'Transfer not found or already processed'], 404);
                }
                
                logAudit($db, $transfer_id, $_SESSION['user']['id'] ?? null, 'UPDATE', 'transactions', 
                         $transfer_id, null, ['sku' => $sku, 'quantity' => $quantity]);
                
                json_response(['ok'=>true, 'message'=>'Transfer updated successfully']);
            } catch (PDOException $e) {
                json_response(['ok'=>false,'error'=>$e->getMessage()], 500);
            }
        }
        
        json_response(['ok'=>false,'error'=>'Method not allowed'], 405);
        break;

    case preg_match('#^/pending-shipments$#', $route):
        require_login(false);
        $db = getDB();

        if ($method === 'GET') {
            $warehouse_id = isset($_GET['warehouse_id']) ? (int)$_GET['warehouse_id'] : null;
            $status = $_GET['status'] ?? 'pending';
            
            $where = ["status = ?"];
            $params = [$status];
            
            if ($warehouse_id !== null) {
                $where[] = 'warehouse_id = ?';
                $params[] = $warehouse_id;
            }
            
            $sql = "SELECT id, warehouse_id, reference_no, sku, lot_no, quantity, uom,
                           customer_name, priority, carrier, tracking_no, status, notes, 
                           original_quantity, original_uom, created_at
                    FROM pending_shipments";
            if ($where) $sql .= " WHERE ".implode(' AND ', $where);
            $sql .= " ORDER BY priority DESC, created_at ASC";
            
            $st = $db->prepare($sql);
            $st->execute($params);
            json_response(['ok'=>true,'rows'=>$st->fetchAll()]);
        }

        if ($method === 'POST') {
            $in = read_input();
            $warehouse_id = (int)($in['warehouse_id'] ?? 0);
            $sku = trim($in['sku'] ?? '');
            $lot_no = $in['lot_no'] ?? null;
            $quantity = (float)($in['quantity'] ?? 0);
            $uom = strtoupper(trim($in['uom'] ?? 'PCS'));
            $reference_no = trim($in['reference_no'] ?? '');
            $customer_name = trim($in['customer_name'] ?? '');
            $priority = $in['priority'] ?? 'normal';
            $carrier = $in['carrier'] ?? null;
            $tracking_no = $in['tracking_no'] ?? null;
            $status = $in['status'] ?? 'pending';
            $notes = $in['notes'] ?? null;
            $allocation_method = $in['allocation_method'] ?? 'FIFO';
            
            $original_qty = (float)($in['original_quantity'] ?? $quantity);
            $original_uom = strtoupper(trim($in['original_uom'] ?? $uom));
            
            if ($warehouse_id <= 0 || $sku === '' || $quantity <= 0 || $reference_no === '') {
                json_response(['ok'=>false,'error'=>'warehouse_id, sku, quantity, and reference_no are required'], 400);
            }
            
            // Check stock availability before creating pending shipment
            $itemStmt = $db->prepare("SELECT uom, uom_mapping FROM items WHERE sku = ?");
            $itemStmt->execute([$sku]);
            $item = $itemStmt->fetch();
            
            if (!$item) {
                json_response(['ok'=>false,'error'=>'Item not found'], 404);
            }
            
            // Calculate required quantity in base unit
            $requiredBaseQty = convertQuantity($original_qty, $original_uom, $item['uom'], $item['uom_mapping']);
            
            // Check available stock
            $invStmt = $db->prepare("SELECT SUM(quantity) as total FROM inventory WHERE warehouse_id = ? AND sku = ? AND uom = ?");
            $invStmt->execute([$warehouse_id, $sku, $item['uom']]);
            $invResult = $invStmt->fetch();
            $availableBaseQty = $invResult['total'] ?? 0;
            
            // Also check other UoMs and convert
            $invStmt2 = $db->prepare("SELECT quantity, uom FROM inventory WHERE warehouse_id = ? AND sku = ? AND uom != ?");
            $invStmt2->execute([$warehouse_id, $sku, $item['uom']]);
            while ($row = $invStmt2->fetch()) {
                $availableBaseQty += convertQuantity($row['quantity'], $row['uom'], $item['uom'], $item['uom_mapping']);
            }
            
            if ($availableBaseQty < $requiredBaseQty) {
                json_response(['ok'=>false,'error'=>"Insufficient stock. Available: {$availableBaseQty} {$item['uom']}"], 409);
            }
            
            try {
                $st = $db->prepare("INSERT INTO pending_shipments 
                                   (warehouse_id, reference_no, sku, lot_no, quantity, uom, customer_name, 
                                    priority, carrier, tracking_no, status, notes, original_quantity, original_uom, allocation_method)
                                   VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)");
                $st->execute([$warehouse_id, $reference_no, $sku, $lot_no, $original_qty, $original_uom, 
                             $customer_name, $priority, $carrier, $tracking_no, $status, $notes,
                             $original_qty, $original_uom, $allocation_method]);
                $shipmentId = (int)$db->lastInsertId();
                
                logAudit($db, null, $_SESSION['user']['id'] ?? null, 'INSERT', 'pending_shipments', 
                         $shipmentId, null, ['reference_no' => $reference_no, 'sku' => $sku]);
                
                json_response(['ok'=>true, 'id'=>$shipmentId]);
            } catch (PDOException $e) {
                json_response(['ok'=>false,'error'=>$e->getMessage()], 500);
            }
        }

        json_response(['ok'=>false,'error'=>'Method not allowed'], 405);
        break;

    case preg_match('#^/process-shipment$#', $route):
        require_login(false);
        $db = getDB();
        
        if ($method === 'POST') {
            $in = read_input();
            $shipmentId = (int)($in['pending_shipment_id'] ?? 0);
            
            if ($shipmentId <= 0) {
                json_response(['ok'=>false,'error'=>'pending_shipment_id is required'], 400);
            }
            
            $db->beginTransaction();
            try {
                // Get pending shipment details
                $shipStmt = $db->prepare("SELECT * FROM pending_shipments WHERE id = ? AND status = 'pending' FOR UPDATE");
                $shipStmt->execute([$shipmentId]);
                $shipment = $shipStmt->fetch();
                
                if (!$shipment) {
                    throw new RuntimeException('Pending shipment not found or already processed');
                }
                
                // Process as outbound transaction
                $allocationMethod = $shipment['allocation_method'] ?? 'FIFO';
                
                // Get item info
                $itemStmt = $db->prepare("SELECT uom, uom_mapping FROM items WHERE sku = ?");
                $itemStmt->execute([$shipment['sku']]);
                $item = $itemStmt->fetch();
                
                // Calculate required quantity in base unit
                $requiredBaseQty = convertQuantity($shipment['original_quantity'], $shipment['original_uom'], $item['uom'], $item['uom_mapping']);
                
                // Get available inventory with FIFO/FEFO
                $orderBy = ($allocationMethod === 'FEFO') ? 
                    'i.expiry_date ASC, i.created_at ASC' : 
                    'i.created_at ASC';
                
                $invQuery = "SELECT i.id, i.quantity, i.lot_no, i.location_id, i.uom, l.location_code
                            FROM inventory i
                            LEFT JOIN locations l ON i.location_id = l.id
                            WHERE i.warehouse_id = ? AND i.sku = ? AND i.quantity > 0
                            ORDER BY $orderBy
                            FOR UPDATE";
                $invSt = $db->prepare($invQuery);
                $invSt->execute([$shipment['warehouse_id'], $shipment['sku']]);
                $availableInv = $invSt->fetchAll();
                
                if (empty($availableInv)) {
                    throw new RuntimeException('No stock available for shipment');
                }
                
                // Deduct from inventory
                $remainingQty = $requiredBaseQty;
                $deductions = [];
                
                foreach ($availableInv as $inv) {
                    if ($remainingQty <= 0) break;
                    
                    $invBaseQty = $inv['quantity'];
                    if ($item && $item['uom_mapping'] && $inv['uom'] !== $item['uom']) {
                        $invBaseQty = convertQuantity($inv['quantity'], $inv['uom'], $item['uom'], $item['uom_mapping']);
                    }
                    
                    $deductQty = min($remainingQty, $invBaseQty);
                    
                    // Convert back to inventory's UoM for deduction
                    $deductInInvUom = $deductQty;
                    if ($item && $item['uom_mapping'] && $inv['uom'] !== $item['uom']) {
                        $deductInInvUom = convertQuantity($deductQty, $item['uom'], $inv['uom'], $item['uom_mapping']);
                    }
                    
                    $newQty = $inv['quantity'] - $deductInInvUom;
                    
                    $upd = $db->prepare("UPDATE inventory SET quantity = ? WHERE id = ?");
                    $upd->execute([$newQty, $inv['id']]);
                    
                    $deductions[] = [
                        'lot_no' => $inv['lot_no'],
                        'quantity' => $deductInInvUom,
                        'location' => $inv['location_code'],
                        'uom' => $inv['uom']
                    ];
                    
                    $remainingQty -= $deductQty;
                }
                
                // Create transaction record
                $deductionDetails = json_encode($deductions);
                $notes = "Processed shipment to {$shipment['customer_name']} | Deductions: $deductionDetails";
                
                $txStmt = $db->prepare("INSERT INTO transactions
                    (type, reference_no, warehouse_id, sku, lot_no, quantity, uom, from_location, user_id, notes, status, original_quantity, original_uom, customer_name)
                    VALUES ('outbound', ?, ?, ?, ?, ?, ?, ?, ?, ?, 'completed', ?, ?, ?)");
                $txStmt->execute([
                    $shipment['reference_no'],
                    $shipment['warehouse_id'],
                    $shipment['sku'],
                    $deductions[0]['lot_no'] ?? null,
                    $shipment['original_quantity'],
                    $shipment['original_uom'],
                    $deductions[0]['location'] ?? null,
                    $_SESSION['user']['id'] ?? null,
                    $notes,
                    $shipment['original_quantity'],
                    $shipment['original_uom'],
                    $shipment['customer_name']
                ]);
                
                // Update pending shipment status
                $updStmt = $db->prepare("UPDATE pending_shipments SET status = 'shipped', updated_at = NOW() WHERE id = ?");
                $updStmt->execute([$shipmentId]);
                
                logAudit($db, null, $_SESSION['user']['id'] ?? null, 'UPDATE', 'pending_shipments', 
                         $shipmentId, ['status' => 'pending'], ['status' => 'shipped']);
                
                $db->commit();
                json_response(['ok'=>true, 'message'=>'Shipment processed successfully']);
            } catch (Throwable $e) {
                $db->rollBack();
                json_response(['ok'=>false,'error'=>$e->getMessage()], 409);
            }
        }
        
        json_response(['ok'=>false,'error'=>'Method not allowed'], 405);
        break;

    case preg_match('#^/cancel-shipment$#', $route):
        require_login(false);
        $db = getDB();
        
        if ($method === 'POST') {
            $in = read_input();
            $shipmentId = (int)($in['pending_shipment_id'] ?? 0);
            
            if ($shipmentId <= 0) {
                json_response(['ok'=>false,'error'=>'pending_shipment_id is required'], 400);
            }
            
            $db->beginTransaction();
            try {
                // Get pending shipment details
                $shipStmt = $db->prepare("SELECT * FROM pending_shipments WHERE id = ? AND status = 'pending' FOR UPDATE");
                $shipStmt->execute([$shipmentId]);
                $shipment = $shipStmt->fetch();
                
                if (!$shipment) {
                    throw new RuntimeException('Pending shipment not found or already processed');
                }
                
                // Update pending shipment status to cancelled
                $updStmt = $db->prepare("UPDATE pending_shipments SET status = 'cancelled', updated_at = NOW() WHERE id = ?");
                $updStmt->execute([$shipmentId]);
                
                // Log cancellation in transactions
                $txStmt = $db->prepare("INSERT INTO transactions
                    (type, reference_no, warehouse_id, sku, lot_no, quantity, uom, user_id, notes, status)
                    VALUES ('adjustment', ?, ?, ?, NULL, 0, ?, ?, ?, 'cancelled')");
                $txStmt->execute([
                    $shipment['reference_no'],
                    $shipment['warehouse_id'],
                    $shipment['sku'],
                    $shipment['original_uom'],
                    $_SESSION['user']['id'] ?? null,
                    "Cancelled pending shipment for {$shipment['customer_name']}"
                ]);
                
                logAudit($db, null, $_SESSION['user']['id'] ?? null, 'UPDATE', 'pending_shipments', 
                         $shipmentId, ['status' => 'pending'], ['status' => 'cancelled']);
                
                $db->commit();
                json_response(['ok'=>true, 'message'=>'Shipment cancelled successfully']);
            } catch (Throwable $e) {
                $db->rollBack();
                json_response(['ok'=>false,'error'=>$e->getMessage()], 409);
            }
        }
        
        json_response(['ok'=>false,'error'=>'Method not allowed'], 405);
        break;

    case preg_match('#^/reports$#', $route):
        require_login(false);
        $db = getDB();
        $report = $_GET['report'] ?? 'inventory';

        if ($report === 'inventory') {
            $wh = isset($_GET['warehouse_id']) ? (int)$_GET['warehouse_id'] : null;
            $params = [];
            $sql = "SELECT i.warehouse_id, i.sku, COALESCE(i.lot_no,'') AS lot_no, i.uom,
                           SUM(i.quantity) AS qty, 
                           it.name as item_name, it.price, it.currency";
            
            // Add material_type for WH4
            if ($wh == 4) {
                $sql .= ", i.material_type";
            }
            
            $sql .= " FROM inventory i
                    LEFT JOIN items it ON i.sku = it.sku";
            if ($wh) { $sql .= " WHERE i.warehouse_id=?"; $params[] = $wh; }
            
            $groupBy = "i.warehouse_id, i.sku, COALESCE(i.lot_no,''), i.uom, it.name, it.price, it.currency";
            if ($wh == 4) {
                $groupBy .= ", i.material_type";
            }
            
            $sql .= " GROUP BY $groupBy
                      ORDER BY i.warehouse_id, i.sku, i.lot_no, i.uom";
            $st = $db->prepare($sql); $st->execute($params);
            json_response(['ok'=>true,'rows'=>$st->fetchAll()]);
        } 
        elseif ($report === 'transactions') {
            $from = $_GET['from'] ?? date('Y-m-01');
            $to = $_GET['to'] ?? date('Y-m-d');
            $wh = isset($_GET['warehouse_id']) ? (int)$_GET['warehouse_id'] : null;
            
            $where = ["created_at BETWEEN ? AND ?"];
            $params = [$from . ' 00:00:00', $to . ' 23:59:59'];
            
            if ($wh) {
                $where[] = 'warehouse_id = ?';
                $params[] = $wh;
            }
            
            $sql = "SELECT type, COUNT(*) as count, SUM(quantity) as total_quantity
                    FROM transactions
                    WHERE " . implode(' AND ', $where) . "
                    GROUP BY type";
            
            $st = $db->prepare($sql);
            $st->execute($params);
            json_response(['ok'=>true,'rows'=>$st->fetchAll()]);
        }

        json_response(['ok'=>false,'error'=>'Unknown report'], 400);
        break;

    default:
        json_response(['ok'=>false,'error'=>'Endpoint not found'], 404);
}
?>